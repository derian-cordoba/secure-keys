module SecureKeys
  module Infrastructure
    module Binary
      # Finds needles in a file of any size: it reads fixed-size chunks, each overlapping the last
      # by the longest needle less one byte, so a match across two chunks is still found, and
      # counted once. Each needle reports its first offset and how many times it occurs.
      class ChunkedSearch
        CHUNK_BYTES = 8 * 1024 * 1024

        # needle: the Domain::BinaryAudit::Needle; offset: the first byte; count: matches
        Hit = Data.define(:needle, :offset, :count)

        # @param chunk_bytes [Integer]
        def initialize(chunk_bytes: CHUNK_BYTES)
          @chunk_bytes = chunk_bytes
        end

        # @param path [String]
        # @param needles [Array<Domain::BinaryAudit::Needle>]
        # @return [Array<Hit>] in the needles' order, only those found
        def call(path:, needles:)
          overlap = needles.map { |needle| needle.bytes.bytesize }.max.to_i - 1
          found = Hash.new { |hash, needle| hash[needle] = [] }

          File.open(path, 'rb') do |file|
            carry = ''.b
            start = 0
            while (chunk = file.read(@chunk_bytes))
              buffer = carry + chunk
              needles.each { |needle| offsets(buffer:, bytes: needle.bytes, base: start, into: found[needle]) }
              keep = [overlap, buffer.bytesize].min
              carry = keep.positive? ? buffer.byteslice(-keep, keep) : ''.b
              start += buffer.bytesize - carry.bytesize
            end
          end

          needles.filter_map do |needle|
            offsets = found[needle].uniq
            Hit.new(needle:, offset: offsets.min, count: offsets.length) unless offsets.empty?
          end
        end

        private

        # Every match of +bytes+ in +buffer+, as offsets in the file
        def offsets(buffer:, bytes:, base:, into:)
          index = buffer.index(bytes)
          while index
            into << (base + index)
            index = buffer.index(bytes, index + 1)
          end
        end
      end
    end
  end
end
