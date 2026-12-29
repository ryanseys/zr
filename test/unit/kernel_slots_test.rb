# frozen_string_literal: true

require "test_helper"
require "prism"

# No collection sees the memory of `Machine.slot`. An object that is only
# there is gone after the next collection, and the call that reads the slot
# can run one before it does. So a def gives a new object to a call in words
# of its root frame (`Machine.roots`), and a def that writes one through a
# pointer gets the pointer from such words.
class KernelSlotsTest < Minitest::Test
  RUNTIME = File.expand_path("../../lib/zr/runtime", __dir__)

  # A def of the kernel: its file, its parameters, the locals that are slots
  # of its own, the calls in it, and whether it gives a Value.
  Routine = Data.define(:path, :params, :slots, :calls, :value)

  def setup
    @routines = Dir[File.join(RUNTIME, "kernel/**/*.rb")].sort.flat_map { |path| routines(path) }.to_h
    @makers = makers
    @writers = writers
  end

  def test_no_def_puts_a_new_object_where_no_collection_sees_it
    lost = @routines.values.flat_map do |r|
      r.calls.filter_map { |n| "#{r.path.delete_prefix("#{RUNTIME}/")}:#{n.location.start_line}: #{n.slice}" if r.slots.intersect?(written(n)) }
    end

    assert_empty lost
  end

  # The defs in the file, by name.
  def routines(path)
    lines = File.readlines(path)
    nodes(Prism.parse_file(path).value).grep(Prism::DefNode).map do |node|
      inner = nodes(node.body)
      slots = inner.filter_map { |n| n.name if n.is_a?(Prism::LocalVariableWriteNode) && machine?(n.value, :slot) }
      params = node.parameters&.requireds.to_a.map(&:name)
      value = lines[node.location.start_line - 2].end_with?("-> value\n")
      [node.name, Routine.new(path, params, slots, inner.grep(Prism::CallNode), value)]
    end
  end

  # The defs that can make an object: those that reach `zr_alloc_slow`.
  def makers = reaching({ zr_alloc_slow: true }) { |r, found| r.calls.any? { |n| n.receiver.nil? && found.key?(n.name) } }

  # The parameters through which a def writes a new object, itself or in a
  # def that it gives them to.
  def writers
    @writers = {}
    reaching(@writers) do |r, _|
      through = r.params.map { |name| r.calls.any? { |n| written(n).include?(name) } }
      through if through.any?
    end
  end

  # `found`, with an entry for each def that the block answers for, asked
  # again until no more come.
  def reaching(found)
    loop do
      more = @routines.filter_map { |name, r| (yes = yield(r, found)) && found[name] != yes && [name, yes] }
      return found if more.empty?

      found.update(more.to_h)
    end
  end

  # The locals of the caller that the call `n` writes a new object through.
  def written(n)
    args = n.arguments&.arguments or return []
    return [base(args[0])] if machine?(n, :store64) && makes?(args[2])
    return [] if n.receiver

    args.zip(@writers[n.name] || []).filter_map { |arg, write| base(arg) if write }
  end

  # The local that an address starts from: `p`, or `p + offset`.
  def base(address)
    address = address.receiver while address.is_a?(Prism::CallNode) && address.receiver
    address.name if address.is_a?(Prism::LocalVariableReadNode)
  end

  # Whether the value is a new object: `Machine.word(zr_str_new(...))`.
  def makes?(value)
    made = machine?(value, :word) ? value.arguments.arguments[0] : value
    made.is_a?(Prism::CallNode) && made.receiver.nil? && @makers.key?(made.name) && @routines.fetch(made.name).value
  end

  def machine?(node, name)
    node.is_a?(Prism::CallNode) && node.name == name && node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Machine
  end

  # `node` and every node below it.
  def nodes(node)
    found = []
    node&.breadth_first_search { |n| found.push(n) && false }
    found
  end
end
