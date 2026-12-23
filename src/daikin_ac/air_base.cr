require "./client"

module DaikinAC
  # A client for the BRP15B61 "AirBase" adapter fitted to ducted systems.
  #
  # It works like `Client`, with the addition of zones. The adapter speaks a
  # variation of the BRP069 protocol: plain HTTP with every path under `/skyfi`,
  # different mode and fan codes, and whole degree set points.
  #
  # ```
  # client = DaikinAC::AirBase.new("192.168.1.52")
  # client.set(power: true, mode: :cool, target_temperature: 23.0)
  # client.zones.map(&.name) # => ["Living", "Bedroom"]
  # client.set_zone(2, on: false)
  # ```
  #
  # The adapter has no energy endpoints or special modes, so `#week_power`,
  # `#year_power`, `#day_power` and `#set_special_mode` raise `ResponseError`.
  class AirBase < Client
    PATH_PREFIX = "/skyfi"

    # Writes replace the full state, so reading and writing back mustn't interleave
    @write_lock = Mutex.new
    @model : ModelInfo? = nil

    # Creates a client for the adapter at *host*. There is no key, these adapters
    # don't authenticate clients.
    def initialize(
      host : String,
      port : Int32 = 80,
      connect_timeout : Time::Span = 5.seconds,
      read_timeout : Time::Span = 10.seconds,
    )
      super(host, tls: false, port: port, connect_timeout: connect_timeout, read_timeout: read_timeout)
    end

    # Current settings: power, mode, target temperature, fan
    def control_info : ControlInfo
      ControlInfo.new(request("/aircon/get_control_info"), Protocol::AirBase)
    end

    # Changes one or more settings, keeping the rest as they are. See `Client#set`.
    #
    # * *target_temperature*: rounded to the nearest 1°C.
    # * *fan_rate*: also leaves airside mode, when it's active.
    # * *fan_auto*: whether the fan stops once the set point is reached, see `ControlInfo#fan_auto?`.
    def set(
      power : Bool? = nil,
      mode : Mode? = nil,
      target_temperature : Float64? = nil,
      target_humidity : Float64? = nil,
      fan_rate : FanRate? = nil,
      fan_direction : FanDirection? = nil,
      fan_auto : Bool? = nil,
    ) : Nil
      @write_lock.synchronize do
        params = self.class.control_params(
          control_info, power, mode, target_temperature, target_humidity, fan_rate, fan_direction, fan_auto
        )
        request("/aircon/set_control_info", params)
      end
      nil
    end

    # The zones in use, empty on systems without a zone controller
    def zones : Array(Zone)
      zone_info.zones(zone_limit)
    end

    # Opens or closes a zone, or changes its set points, keeping the other zones as they are.
    #
    # *number* is the zone's `Zone#number`. Set points are rounded to the nearest
    # 1°C, and need `ModelInfo#zone_temperatures_supported?`.
    #
    # The adapter doesn't object to every zone being closed.
    #
    # ```
    # client.set_zone(1, on: true)
    # client.set_zone(1, cooling_temperature: 23.0)
    # ```
    def set_zone(
      number : Int32,
      on : Bool? = nil,
      cooling_temperature : Float64? = nil,
      heating_temperature : Float64? = nil,
    ) : Nil
      limit = zone_limit
      @write_lock.synchronize do
        info = zone_info
        unless info.zones(limit).any? { |zone| zone.number == number }
          raise ArgumentError.new("zone #{number} is not in use on this unit")
        end

        # The lists arrive percent encoded and the adapter answers PARAM NG when
        # they're encoded again, so unchanged ones go back exactly as received
        lists = {"zone_name" => info.raw["zone_name"], "zone_onoff" => info.raw["zone_onoff"]}
        {"lztemp_c", "lztemp_h"}.each do |key|
          info.raw[key]?.try { |list| lists[key] = list }
        end

        replace(lists, info, "zone_onoff", number, on ? "1" : "0") unless on.nil?
        replace(lists, info, "lztemp_c", number, self.class.format_temperature(cooling_temperature)) if cooling_temperature
        replace(lists, info, "lztemp_h", number, self.class.format_temperature(heating_temperature)) if heating_temperature

        request("/aircon/set_zone_setting", lists.join('&') { |key, list| "#{key}=#{list}" })
      end
      nil
    end

    # Performs a raw request, with *path* relative to `PATH_PREFIX`. See `Client#request`.
    def request(path : String, params : Hash(String, String) | String? = nil, *, retry_auth : Bool = true) : Response
      super("#{PATH_PREFIX}#{path}", params, retry_auth: retry_auth)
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
      fan_auto : Bool? = nil,
    ) : Hash(String, String)
      new_mode = mode || current.mode
      {
        "pow"       => flag(power.nil? ? current.power? : power),
        "mode"      => new_mode.code(Protocol::AirBase),
        "stemp"     => temperature_param(current, new_mode, target_temperature),
        "shum"      => target_humidity.try(&.round.to_i.to_s) || current.raw["shum"]? || "--",
        "f_rate"    => (fan_rate || current.fan_rate).code(Protocol::AirBase),
        "f_auto"    => flag(fan_auto.nil? ? current.fan_auto? : fan_auto),
        "f_airside" => flag(fan_rate.nil? && current.airside?),
        "f_dir"     => (fan_direction || current.fan_direction).code,
        "lpw"       => "",
      }
    end

    # Formats a temperature to the nearest 1°C, as the adapter expects
    def self.format_temperature(temperature : Float64) : String
      temperature.round(:ties_away).to_i.to_s
    end

    private def self.flag(value : Bool) : String
      value ? "1" : "0"
    end

    private def self.temperature_param(current : ControlInfo, mode : Mode, requested : Float64?) : String
      return format_temperature(requested) if requested

      # only heating and cooling have a remembered set point, and it's 0 until first used
      remembered = current.remembered_temperature(mode) if mode != current.mode
      {remembered, current.raw["stemp"]?}.each do |value|
        temperature = value.try(&.to_f?)
        return format_temperature(temperature) if temperature && temperature > 0
      end
      "25"
    end

    private def zone_info : ZoneInfo
      ZoneInfo.new(request("/aircon/get_zone_setting"))
    end

    # The adapter is slow and its capabilities don't change, so they're read once.
    # `nil` when the adapter doesn't report how many zones there are.
    private def zone_limit : Int32?
      (@model ||= model_info).raw.int?("en_zone")
    end

    private def replace(lists : Hash(String, String), info : ZoneInfo, key : String, number : Int32, value : String) : Nil
      values = info.values(key)
      raise ArgumentError.new("zone #{number} has no set point, the unit only opens and closes zones") if number > values.size
      values[number - 1] = value
      lists[key] = values.join("%3b")
    end
  end
end
