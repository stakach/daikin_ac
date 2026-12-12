module DaikinAC
  # A parsed adapter response.
  #
  # The adapter replies with a comma separated list of `key=value` pairs,
  # e.g. `ret=OK,htemp=24.0,hhum=40,otemp=34.0`.
  struct Response
    # Values the adapter uses to mean "no reading" or "not applicable"
    UNSET = {"", "-", "--", "- -", "M", "AL", "AUTO", "*"}

    getter values : Hash(String, String)

    def initialize(@values : Hash(String, String))
    end

    def self.parse(body : String) : Response
      values = {} of String => String
      body.strip.split(',') do |pair|
        key, separator, value = pair.partition('=')
        next if separator.empty?
        values[key] = value
      end
      new(values)
    end

    # The `ret` status, `OK` on success
    def ret : String
      @values["ret"]? || ""
    end

    def ok? : Bool
      ret == "OK"
    end

    def [](key : String) : String
      @values[key]
    end

    def []?(key : String) : String?
      @values[key]?
    end

    def has_key?(key : String) : Bool
      @values.has_key?(key)
    end

    # Returns the value as a `Float64`, or `nil` when missing or unset (`-`, `--`, `M`, ...)
    def float?(key : String) : Float64?
      value = @values[key]?
      return if value.nil? || UNSET.includes?(value)
      value.to_f?
    end

    # Returns the value as an `Int32`, or `nil` when missing or unset
    def int?(key : String) : Int32?
      value = @values[key]?
      return if value.nil? || UNSET.includes?(value)
      value.to_i?
    end

    # `true` when the value is `1`
    def bool(key : String) : Bool
      @values[key]? == "1"
    end

    # The value with `%XX` escapes decoded (used for the unit name)
    def decoded?(key : String) : String?
      @values[key]?.try { |value| URI.decode(value) }
    end

    # Splits a `/` separated list of numbers, used by the energy endpoints
    def list(key : String) : Array(Int32)
      value = @values[key]?
      return [] of Int32 if value.nil? || value.empty?
      value.split('/').map { |item| item.to_i? || 0 }
    end

    def to_s(io : IO) : Nil
      @values.join(io, ',') { |(key, value), joined| joined << key << '=' << value }
    end
  end
end
