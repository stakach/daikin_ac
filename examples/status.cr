# Prints the state of a unit:
# crystal run examples/status.cr -- 192.168.1.50 [key]
# crystal run examples/status.cr -- 192.168.1.52 airbase
require "../src/daikin_ac"

host = ARGV[0]? || abort "usage: status HOST [KEY | airbase]"
client = ARGV[1]? == "airbase" ? DaikinAC::AirBase.new(host) : DaikinAC::Client.new(host, key: ARGV[1]?)

info = client.basic_info
control = client.control_info
sensors = client.sensor_info

puts "#{info.name} (#{client.model_info.model}, firmware #{info.firmware_version})"
puts "  power:   #{control.power? ? "on" : "off"}"
puts "  mode:    #{control.mode}, target #{control.target_temperature || "-"}°C"
puts "  fan:     #{control.fan_rate}, swing #{control.fan_direction}"
puts "  inside:  #{sensors.inside_temperature}°C"
puts "  outside: #{sensors.outside_temperature || "-"}°C"
puts "  uuid:    #{client.uuid}" if client.uuid

if client.is_a?(DaikinAC::AirBase)
  client.zones.each { |zone| puts "  zone #{zone.number}:  #{zone.name}, #{zone.on? ? "on" : "off"}" }
end
