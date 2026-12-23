require "http/client"
require "uri"
require "uuid"

# Local network control of Daikin air conditioners via their Wi-Fi adapter
# (BRP069 / BRP072 series and compatibles, and BRP15B61 for ducted systems).
#
# ```
# client = DaikinAC::Client.new("192.168.1.50", key: "0123456789012")
# client.register
# client.set(power: true, mode: :cool, target_temperature: 22.0)
# client.sensor_info.inside_temperature # => 24.0
# ```
module DaikinAC
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify.downcase }}
end

require "./daikin_ac/errors"
require "./daikin_ac/response"
require "./daikin_ac/types"
require "./daikin_ac/models"
require "./daikin_ac/client"
require "./daikin_ac/air_base"
