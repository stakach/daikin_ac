require "spec"
require "http/server"
require "../src/daikin_ac"

# A minimal in-process Daikin adapter for exercising the client
class FakeAdapter
  CONTROL = "ret=OK,pow=1,mode=3,adv=,stemp=18.0,shum=0,dt1=24.0,dt2=M,dt3=18.0,dt4=25.0,dt5=25.0,dt7=24.0," \
            "dh1=AUTO,dh2=50,dh3=0,dh4=0,dh5=0,dh7=AUTO,dhh=50,b_mode=3,b_stemp=18.0,b_shum=0,alert=255," \
            "f_rate=B,b_f_rate=B,f_dir=0,b_f_dir=0"

  RESPONSES = {
    "/common/basic_info" => "ret=OK,type=aircon,reg=th,dst=1,ver=1_20_0,rev=C8487A4,pow=1,err=0,location=0," \
                            "name=%44%61%69%6b%69%6e%41%50%30%32%35%34%37,icon=0,method=home only,led=1," \
                            "mac=CCC530A4BCA6,ssid=DaikinAP02547,adp_kind=3,pv=3.30",
    "/aircon/get_sensor_info"   => "ret=OK,htemp=24.0,hhum=-,otemp=34.0,err=0,cmpfreq=66",
    "/aircon/get_model_info"    => "ret=OK,model=132B,type=N,pv=3.30,humd=0,en_frate=1,en_fdir=1,s_fdir=3,en_spmode=0,en_ipw_sep=0",
    "/aircon/get_week_power"    => "ret=OK,today_runtime=106,datas=0/0/0/0/0/0/3400",
    "/aircon/get_year_power"    => "ret=OK,previous_year=0/0/0/0/0/0/0/0/0/0/0/0,this_year=0/0/0/0/0/0/0/0/0/0/0/3",
    "/aircon/get_day_power_ex"  => "ret=OK,curr_day_heat=0/1,prev_1day_heat=0/0,curr_day_cool=4/5,prev_1day_cool=2/0",
    "/aircon/set_special_mode"  => "ret=ADV_NG",
    "/aircon/get_scdltimer"     => "ret=PARAM NG,msg=404 Not Found",
    "/aircon/set_control_info"  => "ret=OK",
    "/common/register_terminal" => "ret=OK",
  }

  getter requests = [] of HTTP::Request
  getter registered = Set(String).new
  property? require_registration = false
  property control = CONTROL
  getter port : Int32

  def initialize
    @server = HTTP::Server.new do |context|
      request = context.request
      @requests << request
      uuid = request.headers["X-Daikin-uuid"]?

      if request.path == "/common/register_terminal"
        if request.query_params["key"]? == "0123456789012" && uuid
          @registered << uuid
          context.response.print "ret=OK"
        else
          context.response.status_code = 403
        end
        next
      end

      if require_registration? && !@registered.includes?(uuid)
        context.response.status_code = 403
        next
      end

      body = request.path == "/aircon/get_control_info" ? @control : RESPONSES[request.path]?
      if body
        context.response.print body
      else
        context.response.status_code = 404
      end
    end
    @port = @server.bind_tcp("127.0.0.1", 0).port
    spawn { @server.listen }
    Fiber.yield
  end

  def client(**options)
    DaikinAC::Client.new("127.0.0.1", **options, tls: false, port: @port)
  end

  def close
    @server.close
  end
end

def with_adapter(&)
  adapter = FakeAdapter.new
  begin
    yield adapter
  ensure
    adapter.close
  end
end
