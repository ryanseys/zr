# frozen_string_literal: true

# A probe of the runtime build with three jobs on macOS: not to merge.

require_relative "../obj/model"
require_relative "startup_order"

module Zr
  module Native
    # The order of the functions and the data in the runtime's object.
    #
    # The OS loads a binary page by page, when the program first touches a
    # page, and it reads the pages around it too. A program enters about a
    # tenth of the runtime's functions. In the order of the sources, they
    # are spread over all of its code, so nearly all of it is in memory,
    # and each jump between them finds a cold cache. So the functions that
    # every start enters come first, in the order that it enters them, and
    # then the ones that common programs enter. `StartupOrder` has the two
    # lists. The rest keeps the order of the sources.
    #
    # The data follows the functions: an item comes where the first
    # function refers to it. A program then writes few pages of inline
    # caches and method records, and it shares the others with the file.
    #
    # The order changes no output, so a list that is out of date costs
    # only speed: a name that the object does not have is skipped.
    module Order
      # A function that a unit numbered: its unit, its kind, its number and
      # its own name, which a block does not have.
      NUMBERED = /\A(.+?)_(def|body|blk)_(\d+)(?:_(.+))?\z/
      private_constant :NUMBERED

      module_function

      # Puts the functions and the data of `unit` in the order. Returns `unit`.
      #: (Obj::Unit unit, ?Array[String] first) -> Obj::Unit
      def arrange(unit, first = StartupOrder::START + StartupOrder::COMMON)
        functions = functions(unit.functions, first)
        data = data(functions, unit.data)
        unit.functions.replace(functions)
        unit.data.replace(data)
        unit
      end

      # `all` with the functions of `first` (keys) at the front.
      #: (Array[Obj::Code] all, Array[String] first) -> Array[Obj::Code]
      def functions(all, first)
        by_key = keys(all.map(&:name)).each_with_index.to_h { |key, i| [key, all.fetch(i)] }
        front = first.filter_map { |key| by_key.delete(key) }
        front + by_key.values
      end

      # `all` in the order in which `functions` refer to it. An item comes
      # before the items that it refers to itself.
      #: (Array[Obj::Code] functions, Array[Obj::Datum] all) -> Array[Obj::Datum]
      def data(functions, all)
        left = all.to_h { |datum| [datum.name, datum] }
        placed = [] #: Array[Obj::Datum]
        functions.each do |function|
          todo = named(function, left)
          while (datum = todo.shift)
            placed << datum
            todo = named(datum, left).concat(todo)
          end
        end
        placed + left.values
      end

      # Takes the items that `item` refers to out of `left`.
      #: ((Obj::Code | Obj::Datum) item, Hash[String, Obj::Datum] left) -> Array[Obj::Datum]
      def named(item, left) = item.relocs.filter_map { |reloc| left.delete(reloc.symbol) }

      # A key for each of `names` that stays the same when other functions
      # change. A unit numbers its functions, so one new def changes the
      # numbers in all later names of its file. A key has no such number:
      #
      # - a def or a body: its name, with `~2` for the second one of that
      #   name in its unit;
      # - a block: the key of the last def or body before it, and which
      #   block it is after that one (`zr_core_array_def_first/1`);
      # - any other function: its name.
      #: (Array[String] names) -> Array[String]
      def keys(names)
        keys = names.to_h { |name| [name, name] }
        units = Hash.new { |h, unit| h[unit] = [] } #: Hash[String, Array[[Integer, String, String?, String]]]
        names.each do |name|
          next unless NUMBERED =~ name

          match = Regexp.last_match #: MatchData
          units[match[1].to_s] << [match[3].to_i, match[2].to_s, match[4], name]
        end
        units.each do |unit, rows|
          seen = Hash.new(0) #: Hash[String, Integer]
          owner = unit
          blocks = 0
          rows.sort_by(&:first).each do |_, kind, own, name|
            if kind == "blk"
              keys[name] = "#{owner}/#{blocks += 1}"
            else
              owner = "#{unit}_#{kind}_#{own}"
              count = seen[owner] += 1
              owner = "#{owner}~#{count}" if count > 1
              blocks = 0
              keys[name] = owner
            end
          end
        end
        names.map { |name| keys.fetch(name) }
      end
    end
  end
end
