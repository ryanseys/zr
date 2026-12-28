# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

using Prism::Ruby::Mutation

module Prism
  module Ruby
    # comments.c: the node each comment belongs to, for the attach_comments
    # option. A comment is owned by
    #
    # 1. the node that ends latest on the comment's line before the comment
    #    starts, with ties going to the node that is higher in the tree;
    # 2. otherwise, the innermost node whose location contains the comment, or
    #    the statements child of that node if only whitespace and other
    #    comments come between the statements and the comment, on either side;
    # 3. otherwise, the top-level statements of the program.
    class CommentAttachments
      include Characters

      # The comments by their position in the sorted list, grouped by owner in
      # the order of the owners' ids.
      attr_reader :attachments

      # Each owner's `[index, length]` in `attachments`, by node id. The list
      # ends at the largest id that owns a comment.
      attr_reader :ranges

      # pm_comments_attach: sorts `comments`, the parser's list of
      # `[type, start, end]`, in place by where each starts.
      def initialize(source, comments, root)
        @source = source
        @attachments = []
        @ranges = []
        return if comments.empty?

        comments.replace(comments.each_with_index.sort_by { |(_type, start, _finish), index| [start, index] }.map(&:first))
        @comments = comments
        @starts = comments.map { |_type, start, _finish| start }
        @attached = Array.new(comments.size)
        # A disjoint set: the next index at or after each that no node has
        # claimed.
        @unclaimed = Array.new(comments.size + 1) { |index| index }

        visit(root)

        @attached.map! { |node| (node || root.statements).node_id }
        @attachments = @attached.each_with_index.sort.map(&:last)
        @ranges = Array.new(@attached.max + 1) { [0, 0] }
        @attachments.each_with_index do |comment, index|
          range = @ranges[@attached[comment]]
          range[0] = index if range[1].zero?
          range[1] += 1
        end
      end

      private

      def comment_end(index) = @comments[index][2]

      # pm_comments_lower_bound: the first comment that starts at or after
      # `offset`.
      def lower_bound(offset) = @starts.bsearch_index { |start| start >= offset } || @starts.size

      # pm_comments_unclaimed
      def unclaimed(index)
        while @unclaimed[index] != index
          @unclaimed[index] = @unclaimed[@unclaimed[index]]
          index = @unclaimed[index]
        end
        index
      end

      # pm_comments_blank_before: the earliest offset from which only
      # whitespace and comments come before `offset`.
      def blank_before(offset)
        index = lower_bound(offset)
        loop do
          offset -= 1 while offset > 0 && whitespace?(@source.getbyte(offset - 1))
          return offset if index == 0
          # An embedded document ends past its newline, so the whitespace may
          # start inside a comment.
          return offset if @starts[index - 1] >= offset || comment_end(index - 1) < offset

          offset = @starts[index - 1]
          index -= 1
        end
      end

      # pm_comments_blank_after: the latest offset, up to `limit`, before
      # which only whitespace and comments come after `offset`.
      def blank_after(offset, limit)
        index = lower_bound(offset)
        loop do
          offset += 1 while offset < limit && whitespace?(@source.getbyte(offset))
          return offset if @starts[index] != offset

          offset = comment_end(index)
          index += 1
        end
      end

      # pm_comments_visit: the node's children first, in the order of the
      # source, so that the innermost node claims a comment.
      def visit(node)
        children = node.compact_child_nodes.each_with_index.sort_by { |child, index| [child.start_offset, index] }.map(&:first)
        children.each { |child| visit(child) }

        after = lower_bound(node.end_offset)
        attach_trailing(node, after)
        attach_inner(node, children, after) if after > 0 && @starts[after - 1] >= node.start_offset
      end

      # The comment on the line where the node ends.
      def attach_trailing(node, after)
        return if after >= @starts.size || node.is_a?(ProgramNode) || node.is_a?(StatementsNode)

        finish = node.end_offset
        return if finish != node.start_offset && @source.getbyte(finish - 1) == 0x0A

        start = @starts[after]
        newline = @source.byteindex("\n", finish)
        return if newline && newline < start

        attached = @attached[after]
        attached_end = attached.nil? ? 0 : attached.end_offset
        @attached[after] = node if finish >= attached_end || attached_end > start
      end

      # The comments within the node that no node inside it claimed.
      def attach_inner(node, children, after)
        index = unclaimed(lower_bound(node.start_offset))
        child_index = 0
        leading = trailing = nil
        leading_boundary = trailing_boundary = 0

        while index < after && comment_end(index) <= node.end_offset
          if @attached[index].nil?
            attached = node
            child_index += 1 while child_index < children.size && children[child_index].start_offset < comment_end(index)

            child = children[child_index]
            if child.is_a?(StatementsNode)
              unless child.equal?(leading)
                leading = child
                leading_boundary = blank_before(child.start_offset)
              end
              attached = child if @starts[index] >= leading_boundary
            end

            if attached.equal?(node) && child_index > 0
              child = children[child_index - 1]

              # A rescue clause ends at its last statement, and the first
              # clause contains those after it, so this comment belongs to the
              # statements of the last clause.
              if child.is_a?(RescueNode)
                child = child.subsequent while child.subsequent
                child = child.statements
              end

              if child.is_a?(StatementsNode) && child.end_offset <= @starts[index]
                unless child.equal?(trailing)
                  trailing = child
                  trailing_boundary = blank_after(child.end_offset, node.end_offset)
                end
                attached = child if comment_end(index) <= trailing_boundary
              end
            end

            @attached[index] = attached
          end

          @unclaimed[index] = index + 1
          index = unclaimed(index + 1)
        end
      end
    end
  end
end
