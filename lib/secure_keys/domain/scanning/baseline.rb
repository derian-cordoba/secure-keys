require 'digest'
require_relative 'finding'

module SecureKeys
  module Domain
    module Scanning
      # Findings a team has reviewed and accepted, so `validate scan` and `validate lint`
      # only fail on new ones.
      #
      # A finding is identified by a fingerprint of its file, type and *redacted* line (never
      # the raw secret), without the line number, so moving code around keeps it accepted
      # while changing the flagged line makes it new again.
      class Baseline
        VERSION = 1

        # @param fingerprints [Enumerable<String>]
        def initialize(fingerprints: [])
          @fingerprints = fingerprints.to_set
        end

        def self.fingerprint(finding)
          file = finding.file.to_s.delete_prefix('./')
          Digest::SHA256.hexdigest([file, finding.type, finding.full_line].join("\0"))
        end

        # @return [Array(Array<Finding>, Array<Finding>)] [new findings, accepted findings]
        def partition(findings)
          findings.partition { |finding| !@fingerprints.include?(self.class.fingerprint(finding)) }
        end

        def empty?
          @fingerprints.empty?
        end

        def size
          @fingerprints.size
        end
      end
    end
  end
end
