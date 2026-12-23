module DaikinAC
  # Adapter and unit details from `/common/basic_info`
  struct BasicInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    # The unit's display name
    def name : String?
      raw.decoded?("name")
    end

    # MAC address of the adapter, upper case without separators
    def mac : String?
      raw["mac"]?
    end

    # Firmware version, e.g. `1.20.0`
    def firmware_version : String?
      raw["ver"]?.try &.tr("_", ".")
    end

    # Device type, normally `aircon`
    def type : String?
      raw["type"]?
    end

    def power? : Bool
      raw.bool("pow")
    end

    def error_code : Int32?
      raw.int?("err")
    end

    def region : String?
      raw["reg"]?
    end

    def ssid : String?
      raw["ssid"]?
    end

    def led? : Bool
      raw.bool("led")
    end

    # Adapter hardware kind (`adp_kind`)
    def adapter_kind : Int32?
      raw.int?("adp_kind")
    end

    # Protocol version (`pv`)
    def protocol_version : String?
      raw["pv"]?
    end
  end

  # Current settings from `/aircon/get_control_info`
  struct ControlInfo
    getter raw : Response
    getter protocol : Protocol

    def initialize(@raw : Response, @protocol : Protocol = Protocol::Standard)
    end

    def power? : Bool
      raw.bool("pow")
    end

    def mode : Mode
      Mode.from_code(raw["mode"], protocol)
    end

    # What a ducted unit is doing right now, which in `Mode::Auto` is either
    # `Mode::Heat` or `Mode::Cool`. `nil` on adapters that don't report it.
    def operating_mode : Mode?
      raw["operate"]?.try { |code| Mode.from_code(code, protocol) }
    end

    # Target temperature in °C, `nil` in modes without one (fan, dry)
    def target_temperature : Float64?
      raw.float?("stemp")
    end

    # Target humidity in %, `nil` when not applicable
    def target_humidity : Float64?
      raw.float?("shum")
    end

    def fan_rate : FanRate
      FanRate.from_code(raw["f_rate"], protocol)
    end

    # Whether a ducted unit's fan runs at `#fan_rate` only on demand, stopping
    # once the set point is reached (`f_auto`). Shown as "Low/Auto" and so on by
    # Daikin's app. This is separate from `FanRate::Auto`, where the unit picks the speed.
    def fan_auto? : Bool
      raw.bool("f_auto")
    end

    # Whether a ducted unit is in airside fan mode (`f_airside`)
    def airside? : Bool
      raw.bool("f_airside")
    end

    def fan_direction : FanDirection
      FanDirection.from_code(raw["f_dir"])
    end

    # Active special modes (powerful, econo, streamer)
    def special_modes : Array(SpecialMode)
      SpecialMode.parse_adv(raw["adv"]?)
    end

    def powerful? : Bool
      special_modes.includes?(SpecialMode::Powerful)
    end

    def econo? : Bool
      special_modes.includes?(SpecialMode::Econo)
    end

    def streamer? : Bool
      special_modes.includes?(SpecialMode::Streamer)
    end

    # The target temperature the unit remembers for *mode* (`dtN`), as sent to the adapter
    def remembered_temperature(mode : Mode) : String?
      raw["dt#{mode.code(protocol)}"]?
    end

    # The target humidity the unit remembers for *mode* (`dhN`), as sent to the adapter
    def remembered_humidity(mode : Mode) : String?
      raw["dh#{mode.code(protocol)}"]?
    end
  end

  # Readings from `/aircon/get_sensor_info`
  struct SensorInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Indoor temperature in °C
    def inside_temperature : Float64?
      raw.float?("htemp")
    end

    # Indoor relative humidity in %, `nil` when the unit has no humidity sensor
    def inside_humidity : Float64?
      raw.float?("hhum")
    end

    # Outdoor temperature in °C, `nil` when unavailable (often while the unit is off)
    def outside_temperature : Float64?
      raw.float?("otemp")
    end

    # Compressor frequency in Hz
    def compressor_frequency : Int32?
      raw.int?("cmpfreq")
    end

    def error_code : Int32?
      raw.int?("err")
    end
  end

  # Capabilities from `/aircon/get_model_info`
  struct ModelInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    def model : String?
      raw["model"]?
    end

    def fan_rate_supported? : Bool
      raw.bool("en_frate")
    end

    def fan_direction_supported? : Bool
      raw.bool("en_fdir")
    end

    # The swing directions the unit supports (`s_fdir` bit field)
    def supported_fan_directions : FanDirection
      FanDirection.from_value?(raw.int?("s_fdir") || 0) || FanDirection::Stop
    end

    def humidity_supported? : Bool
      raw.bool("humd")
    end

    # Whether `Client#set_special_mode` is available
    def special_modes_supported? : Bool
      raw.bool("en_spmode")
    end

    # Whether the unit reports energy use split by heating and cooling (`Client#day_power`)
    def separate_energy_reporting? : Bool
      raw.bool("en_ipw_sep")
    end

    # Number of zones a ducted unit controls, 0 without a zone controller
    def zone_count : Int32
      raw.int?("en_zone") || 0
    end

    # Whether zones have their own set points ("linear zone control"). The
    # dampers then manage the airflow, so the fan rate may not be adjustable.
    def zone_temperatures_supported? : Bool
      raw.bool("en_linear_zone")
    end

    # Whether a ducted unit has `Mode::Auto`
    def auto_mode_supported? : Bool
      raw.bool("en_auto")
    end

    # Whether a ducted unit has `Mode::Dry`
    def dry_mode_supported? : Bool
      raw.bool("en_dry")
    end

    # Number of fixed fan speeds a ducted unit has
    def fan_rate_steps : Int32?
      raw.int?("frate_steps")
    end

    # Whether a ducted unit reports automatic fan support
    def fan_auto_supported? : Bool
      raw.bool("en_frate_auto")
    end

    # Set points a ducted unit accepts when cooling, in °C
    def cooling_range : Range(Float64, Float64)?
      temperature_range("cool")
    end

    # Set points a ducted unit accepts when heating, in °C
    def heating_range : Range(Float64, Float64)?
      temperature_range("heat")
    end

    private def temperature_range(prefix : String) : Range(Float64, Float64)?
      low = raw.float?("#{prefix}_l")
      high = raw.float?("#{prefix}_h")
      low..high if low && high
    end
  end

  # One zone of a ducted system
  record Zone,
    # Position on the zone controller, starting from 1
    number : Int32,
    # Name given to the zone on the wall controller
    name : String,
    # Whether the zone's damper is open
    on : Bool,
    # Set point when cooling in °C, `nil` without `ModelInfo#zone_temperatures_supported?`
    cooling_temperature : Float64? = nil,
    # Set point when heating in °C, `nil` without `ModelInfo#zone_temperatures_supported?`
    heating_temperature : Float64? = nil do
    def on? : Bool
      on
    end
  end

  # Zones of a ducted system, from `/aircon/get_zone_setting`
  struct ZoneInfo
    getter raw : Response

    def initialize(@raw : Response)
    end

    # The zones in use. The adapter always lists 8, so this leaves out those
    # beyond *count*, and those with a blank or `-` placeholder name.
    def zones(count : Int32? = nil) : Array(Zone)
      states = values("zone_onoff")
      cooling = values("lztemp_c")
      heating = values("lztemp_h")

      zones = [] of Zone
      values("zone_name").each_with_index do |name, index|
        break if count && index >= count
        state = states[index]? || break
        name = name.strip
        next if name.empty? || name == "-"
        zones << Zone.new(index + 1, name, state == "1", cooling[index]?.try(&.to_f?), heating[index]?.try(&.to_f?))
      end
      zones
    end

    # Splits one of the adapter's percent encoded, `;` separated lists
    def values(key : String) : Array(String)
      value = raw.decoded?(key)
      return [] of String if value.nil? || value.empty?
      value.split(';')
    end
  end

  # Energy use from `/aircon/get_week_power`
  struct WeekPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Run time today, in minutes
    def today_runtime : Int32?
      raw.int?("today_runtime")
    end

    # Energy used per day in Wh, oldest first, the last entry is today
    def daily_watt_hours : Array(Int32)
      raw.list("datas")
    end
  end

  # Energy use from `/aircon/get_year_power`
  struct YearPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    # Energy used per month this year in kWh, January first
    def this_year : Array(Int32)
      raw.list("this_year")
    end

    # Energy used per month last year in kWh, January first
    def previous_year : Array(Int32)
      raw.list("previous_year")
    end
  end

  # Hourly energy use from `/aircon/get_day_power_ex`, in 0.1 kWh units per hour.
  #
  # Only populated on units where `ModelInfo#separate_energy_reporting?` is `true`.
  struct DayPower
    getter raw : Response

    def initialize(@raw : Response)
    end

    def today_cooling : Array(Int32)
      raw.list("curr_day_cool")
    end

    def today_heating : Array(Int32)
      raw.list("curr_day_heat")
    end

    def yesterday_cooling : Array(Int32)
      raw.list("prev_1day_cool")
    end

    def yesterday_heating : Array(Int32)
      raw.list("prev_1day_heat")
    end

    # Total energy used today in kWh
    def today_kwh : Float64
      (today_cooling.sum + today_heating.sum) / 10.0
    end

    # Total energy used yesterday in kWh
    def yesterday_kwh : Float64
      (yesterday_cooling.sum + yesterday_heating.sum) / 10.0
    end
  end
end
