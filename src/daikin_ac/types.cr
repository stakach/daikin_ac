module DaikinAC
  # Operating mode (`mode` parameter)
  enum Mode
    Auto = 0
    Dry  = 2
    Cool = 3
    Heat = 4
    Fan  = 6

    # Parses the adapter's mode code. Firmware variants report auto as 0, 1 or 7.
    def self.from_code(code : String) : Mode
      case code
      when "0", "1", "7" then Auto
      when "2"           then Dry
      when "3"           then Cool
      when "4"           then Heat
      when "6"           then Fan
      else
        raise ArgumentError.new("unknown Daikin mode code: #{code.inspect}")
      end
    end

    def code : String
      value.to_s
    end
  end

  # Fan speed (`f_rate` parameter)
  enum FanRate
    Auto
    # Quiet / night mode (`B`)
    Silence
    Level1
    Level2
    Level3
    Level4
    Level5

    def self.from_code(code : String) : FanRate
      case code
      when "A" then Auto
      when "B" then Silence
      when "3" then Level1
      when "4" then Level2
      when "5" then Level3
      when "6" then Level4
      when "7" then Level5
      else
        raise ArgumentError.new("unknown Daikin fan rate code: #{code.inspect}")
      end
    end

    def code : String
      case self
      in .auto?    then "A"
      in .silence? then "B"
      in .level1?  then "3"
      in .level2?  then "4"
      in .level3?  then "5"
      in .level4?  then "6"
      in .level5?  then "7"
      end
    end
  end

  # Louvre swing (`f_dir` parameter), a bit field of vertical and horizontal
  enum FanDirection
    Stop       = 0
    Vertical   = 1
    Horizontal = 2
    Both       = 3

    def self.from_code(code : String) : FanDirection
      from_value?(code.to_i? || -1) || raise ArgumentError.new("unknown Daikin fan direction code: #{code.inspect}")
    end

    def code : String
      value.to_s
    end
  end

  # Special operating modes reported in the `adv` field of the control info
  enum SpecialMode
    Powerful
    Econo
    Streamer

    # Parses the `adv` field, for example `2/13` is powerful + streamer
    def self.parse_adv(adv : String?) : Array(SpecialMode)
      return [] of SpecialMode if adv.nil? || adv.empty?
      adv.split('/').compact_map do |code|
        case code
        when "2"  then Powerful
        when "12" then Econo
        when "13" then Streamer
        end
      end
    end
  end
end
