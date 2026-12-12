module DaikinAC
  # Base class for all errors raised by this library
  class Error < Exception
  end

  # The adapter refused the request with `403 Forbidden`.
  #
  # Adapters that use HTTPS (BRP072C and newer) only answer clients whose
  # `X-Daikin-uuid` has been registered with `Client#register`. A power cut or
  # adapter reset can clear the registration.
  class AuthenticationError < Error
  end

  # The adapter returned an unexpected HTTP status
  class HTTPError < Error
    getter status_code : Int32

    def initialize(@status_code : Int32, message : String)
      super(message)
    end
  end

  # The adapter answered but reported a failure in its `ret` field,
  # for example `PARAM NG` or `ADV_NG`.
  class ResponseError < Error
    getter ret : String
    getter response : Response

    def initialize(@ret : String, @response : Response, path : String)
      details = response["msg"]?.try { |msg| " (#{msg})" }
      super("#{path} failed with ret=#{ret}#{details}")
    end
  end
end
