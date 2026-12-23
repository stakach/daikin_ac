module DaikinAC
  # A client for one Daikin Wi-Fi adapter. Use `AirBase` for ducted systems.
  #
  # Older adapters (BRP069 series) speak plain HTTP with no authentication.
  # Newer adapters (BRP072C and later) only answer over HTTPS and require the
  # client to register a UUID using the 13 digit key printed on the adapter.
  #
  # ```
  # # Older adapter
  # client = DaikinAC::Client.new("192.168.1.50")
  #
  # # Newer adapter: registers automatically on first use
  # client = DaikinAC::Client.new("192.168.1.51", key: "0123456789012")
  # client.control_info
  # client.uuid # => store this and pass it back as `uuid:` next time
  # ```
  #
  # A client is safe to share between fibers: requests are serialised.
  class Client
    HEADER_UUID = "X-Daikin-uuid"

    # Adapters close the connection after every response and their handshakes
    # are slow: around a second for ECDHE, half that for RSA key exchange.
    # The adapter certificate is self-signed so it can't be verified either way.
    FAST_CIPHERS = "AES128-GCM-SHA256:AES256-GCM-SHA384:DEFAULT"

    # The TLS context used when none is given: no certificate verification,
    # TLS 1.2 only (adapters don't support 1.3 and parsing the larger 1.3
    # client hello slows the handshake) and cheaper ciphers preferred.
    #
    # Older adapter firmware, such as 1_16_0, doesn't support secure
    # renegotiation (RFC 5746), which OpenSSL 3 refuses to connect to unless
    # legacy servers are allowed.
    def self.default_tls_context : OpenSSL::SSL::Context::Client
      context = OpenSSL::SSL::Context::Client.insecure
      context.add_options(OpenSSL::SSL::Options::NO_TLS_V1_3 | OpenSSL::SSL::Options::LEGACY_SERVER_CONNECT)
      context.ciphers = FAST_CIPHERS
      context
    end

    @mutex = Mutex.new
    @http : HTTP::Client? = nil
    @tls_context : OpenSSL::SSL::Context::Client?

    getter host : String
    getter port : Int32
    getter? tls : Bool

    # The UUID registered with the adapter (HTTPS adapters only)
    getter uuid : String?

    # The 13 digit key printed on the adapter, used to register a UUID
    property key : String?

    # Creates a client for the adapter at *host*.
    #
    # * *key*: the 13 digit key from the adapter sticker. When given, a UUID is
    #   generated (unless *uuid* is given) and registered automatically whenever
    #   the adapter answers `403 Forbidden`.
    # * *uuid*: a UUID already registered with the adapter, with or without dashes.
    # * *tls*: whether to use HTTPS. Defaults to `true` when a *key* or *uuid* is given.
    # * *port*: defaults to 443 for HTTPS and 80 for HTTP.
    # * *tls_context*: overrides `.default_tls_context`.
    def initialize(
      @host : String,
      key : String? = nil,
      uuid : String? = nil,
      tls : Bool? = nil,
      port : Int32? = nil,
      @connect_timeout : Time::Span = 5.seconds,
      @read_timeout : Time::Span = 10.seconds,
      tls_context : OpenSSL::SSL::Context::Client? = nil,
    )
      @key = key
      @tls_context = tls_context
      @tls = tls.nil? ? !(key.nil? && uuid.nil?) : tls
      @port = port || (@tls ? 443 : 80)
      @uuid = uuid.try &.delete('-').downcase
      @uuid = UUID.random.hexstring if @uuid.nil? && key
    end

    # Registers `#uuid` with the adapter using *key* and returns the UUID.
    #
    # Only required for HTTPS adapters. Registration survives until the adapter
    # loses power or is reset; registering an already registered UUID is harmless.
    def register(key : String? = @key) : String
      raise ArgumentError.new("a key is required to register with the adapter") unless key
      @key = key
      uuid = (@uuid ||= UUID.random.hexstring)
      request("/common/register_terminal", {"key" => key}, retry_auth: false)
      uuid
    end

    # Adapter and unit details
    def basic_info : BasicInfo
      BasicInfo.new(request("/common/basic_info"))
    end

    # Current settings: power, mode, target temperature, fan
    def control_info : ControlInfo
      ControlInfo.new(request("/aircon/get_control_info"))
    end

    # Indoor and outdoor readings
    def sensor_info : SensorInfo
      SensorInfo.new(request("/aircon/get_sensor_info"))
    end

    # Model and capabilities
    def model_info : ModelInfo
      ModelInfo.new(request("/aircon/get_model_info"))
    end

    # Energy use for the last 7 days
    def week_power : WeekPower
      WeekPower.new(request("/aircon/get_week_power"))
    end

    # Energy use per month for this year and last
    def year_power : YearPower
      YearPower.new(request("/aircon/get_year_power"))
    end

    # Hourly energy use for today and yesterday, split by heating and cooling.
    # Requires `ModelInfo#separate_energy_reporting?`
    def day_power : DayPower
      DayPower.new(request("/aircon/get_day_power_ex"))
    end

    # Changes one or more settings, keeping the rest as they are.
    #
    # The adapter needs every control parameter on each write, so this reads the
    # current settings first. When only the *mode* changes, the unit's
    # remembered temperature and humidity for that mode are used.
    #
    # ```
    # client.set(power: true, mode: :cool, target_temperature: 22.5)
    # client.set(fan_rate: :silence, fan_direction: :vertical)
    # ```
    def set(
      power : Bool? = nil,
      mode : Mode? = nil,
      target_temperature : Float64? = nil,
      target_humidity : Float64? = nil,
      fan_rate : FanRate? = nil,
      fan_direction : FanDirection? = nil,
    ) : Nil
      current = control_info
      params = self.class.control_params(current, power, mode, target_temperature, target_humidity, fan_rate, fan_direction)
      request("/aircon/set_control_info", params)
      nil
    end

    def power_on : Nil
      set(power: true)
    end

    def power_off : Nil
      set(power: false)
    end

    def mode=(mode : Mode)
      set(mode: mode)
    end

    def target_temperature=(temperature : Float64)
      set(target_temperature: temperature)
    end

    def fan_rate=(rate : FanRate)
      set(fan_rate: rate)
    end

    def fan_direction=(direction : FanDirection)
      set(fan_direction: direction)
    end

    # Turns powerful, econo or streamer mode on or off.
    #
    # Only available when `ModelInfo#special_modes_supported?` is `true`.
    def set_special_mode(mode : SpecialMode, enabled : Bool) : Nil
      flag = enabled ? "1" : "0"
      params = case mode
               in .powerful? then {"set_spmode" => flag, "spmode_kind" => "1"}
               in .econo?    then {"set_spmode" => flag, "spmode_kind" => "2"}
               in .streamer? then {"en_streamer" => flag}
               end
      request("/aircon/set_special_mode", params)
      nil
    end

    # Builds the full `set_control_info` parameter set from the *current*
    # settings and the requested changes.
    def self.control_params(
      current : ControlInfo,
      power : Bool? = nil,
      mode : Mode? = nil,
      target_temperature : Float64? = nil,
      target_humidity : Float64? = nil,
      fan_rate : FanRate? = nil,
      fan_direction : FanDirection? = nil,
    ) : Hash(String, String)
      new_mode = mode || current.mode
      {
        "pow"    => (power.nil? ? current.power? : power) ? "1" : "0",
        "mode"   => new_mode.code,
        "stemp"  => temperature_param(current, new_mode, target_temperature),
        "shum"   => humidity_param(current, new_mode, target_humidity),
        "f_rate" => (fan_rate || current.fan_rate).code,
        "f_dir"  => (fan_direction || current.fan_direction).code,
      }
    end

    # Formats a temperature to the nearest 0.5°C, as the adapter expects
    def self.format_temperature(temperature : Float64) : String
      ((temperature * 2).round / 2).to_s
    end

    private def self.temperature_param(current : ControlInfo, mode : Mode, requested : Float64?) : String
      return format_temperature(requested) if requested

      stemp = current.raw["stemp"]?
      stemp = current.remembered_temperature(mode) || stemp if mode != current.mode

      # the adapter rejects an unset value in modes that need a set point
      return "25.0" if stemp.nil? || (stemp == "--" && mode.in?(Mode::Auto, Mode::Cool, Mode::Heat))
      stemp
    end

    private def self.humidity_param(current : ControlInfo, mode : Mode, requested : Float64?) : String
      return requested.round.to_i.to_s if requested

      shum = current.raw["shum"]?
      shum = current.remembered_humidity(mode) || shum if mode != current.mode
      return "0" if shum.nil? || shum == "--"
      shum
    end

    # Performs a raw request against the adapter and returns the parsed response.
    #
    # *params* given as a `String` are sent as they are, so must already be encoded.
    #
    # Raises `AuthenticationError` on `403`, `HTTPError` on other non-200
    # statuses and `ResponseError` when `ret` is not `OK`.
    def request(path : String, params : Hash(String, String) | String? = nil, *, retry_auth : Bool = true) : Response
      query = params.is_a?(Hash) ? URI::Params.encode(params) : params
      resource = query && !query.empty? ? "#{path}?#{query}" : path
      status, body = perform(resource)

      if status == 403
        if retry_auth && (key = @key)
          register(key)
          status, body = perform(resource)
        end
        if status == 403
          raise AuthenticationError.new(
            "adapter refused the request (403 Forbidden): " +
            (@uuid ? "register the uuid using the key printed on the adapter" : "a key or registered uuid is required")
          )
        end
      end

      raise HTTPError.new(status, "#{path} failed with HTTP #{status}") unless status == 200

      response = Response.parse(body)
      raise ResponseError.new(response.ret, response, path) unless response.ok?
      response
    end

    # Closes the underlying connection
    def close : Nil
      @mutex.synchronize do
        @http.try &.close
        @http = nil
      end
    end

    protected def perform(resource : String) : {Int32, String}
      headers = HTTP::Headers.new
      if uuid = @uuid
        headers[HEADER_UUID] = uuid
      end

      @mutex.synchronize do
        attempt = 0
        loop do
          attempt += 1
          begin
            response = http.get(resource, headers: headers)
            break {response.status_code, response.body}
          rescue error : IO::Error
            # adapters drop idle keep-alive connections, reconnect once
            reset_connection
            raise error if attempt > 1
          rescue error : OpenSSL::Error
            reset_connection
            raise error
          rescue error
            # HTTP::Client raises a plain Exception for a reply that isn't valid
            # HTTP, which leaves the connection in an unknown state
            reset_connection
            raise ConnectionError.new("#{@host} sent an invalid reply: #{error.message}", cause: error)
          end
        end
      end
    end

    private def reset_connection : Nil
      @http.try &.close
    rescue
      # closing a broken connection can fail too, it's dropped either way
    ensure
      @http = nil
    end

    private def http : HTTP::Client
      @http ||= begin
        tls = @tls ? (@tls_context ||= self.class.default_tls_context) : nil
        client = HTTP::Client.new(@host, @port, tls: tls)
        client.connect_timeout = @connect_timeout
        client.read_timeout = @read_timeout
        client
      end
    end
  end
end
