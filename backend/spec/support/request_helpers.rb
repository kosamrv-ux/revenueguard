# frozen_string_literal: true

module RequestHelpers
  def auth_headers_for(user)
    post "/auth/sign_in", params: { user: { email: user.email, password: "Password1!" } }, as: :json
    token = JSON.parse(response.body)["access_token"]
    { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" }
  end

  def json_response
    JSON.parse(response.body)
  end

  def json_data
    json_response["data"]
  end

  def json_errors
    json_response["error"]
  end
end
