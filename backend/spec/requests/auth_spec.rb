# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Auth endpoints", type: :request do
  let(:password) { "Password1!" }
  let(:user)     { create(:user, password: password, password_confirmation: password) }

  # ---------------------------------------------------------------
  # POST /auth/sign_in
  # ---------------------------------------------------------------
  describe "POST /auth/sign_in" do
    context "with valid credentials" do
      it "returns 200 with user payload" do
        post "/auth/sign_in",
          params: { user: { email: user.email, password: password } }.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json.dig("data", "user", "email")).to eq(user.email)
      end

      it "includes a JWT Bearer token in Authorization header" do
        post "/auth/sign_in",
          params: { user: { email: user.email, password: password } }.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response.headers["Authorization"]).to start_with("Bearer ")
      end

      it "includes org memberships in the response" do
        org = create(:organization)
        create(:membership, user: user, organization: org, role: "owner")

        post "/auth/sign_in",
          params: { user: { email: user.email, password: password } }.to_json,
          headers: { "Content-Type" => "application/json" }

        orgs = response.parsed_body.dig("data", "organizations")
        expect(orgs).to be_an(Array)
        expect(orgs.first["organization_id"]).to eq(org.id)
      end
    end

    context "with invalid credentials" do
      it "returns 401" do
        post "/auth/sign_in",
          params: { user: { email: user.email, password: "wrong!" } }.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body.dig("error", "code")).to eq("INVALID_CREDENTIALS")
      end
    end

    context "with non-existent email" do
      it "returns 401" do
        post "/auth/sign_in",
          params: { user: { email: "nobody@example.com", password: password } }.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  # ---------------------------------------------------------------
  # POST /auth/register
  # ---------------------------------------------------------------
  describe "POST /auth/register" do
    let(:valid_params) do
      {
        user: {
          email: "newuser@example.com",
          password: "NewPass1!",
          password_confirmation: "NewPass1!",
          first_name: "Test",
          last_name: "User"
        }
      }
    end

    context "with valid params" do
      it "creates a user and returns 201" do
        expect {
          post "/auth/register",
            params: valid_params.to_json,
            headers: { "Content-Type" => "application/json" }
        }.to change(User, :count).by(1)

        expect(response).to have_http_status(:created)
      end

      it "returns the user data" do
        post "/auth/register",
          params: valid_params.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response.parsed_body.dig("data", "user", "email")).to eq("newuser@example.com")
      end
    end

    context "with mismatched passwords" do
      it "returns 422" do
        params = valid_params.deep_merge(user: { password_confirmation: "DifferentPass!" })
        post "/auth/register",
          params: params.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.dig("error", "code")).to eq("REGISTRATION_FAILED")
      end
    end

    context "with duplicate email" do
      before { create(:user, email: "newuser@example.com") }

      it "returns 422 with a descriptive error" do
        post "/auth/register",
          params: valid_params.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  # ---------------------------------------------------------------
  # DELETE /auth/sign_out
  # ---------------------------------------------------------------
  describe "DELETE /auth/sign_out" do
    it "returns 200 and signs the user out" do
      headers = auth_headers_for(user)
      delete "/auth/sign_out", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("meta", "message")).to include("Signed out")
    end
  end

  # ---------------------------------------------------------------
  # POST /auth/refresh
  # ---------------------------------------------------------------
  describe "POST /auth/refresh" do
    it "returns a new token" do
      headers = auth_headers_for(user)
      post "/auth/refresh", headers: headers

      expect(response).to have_http_status(:ok)
      expect(response.headers["Authorization"]).to start_with("Bearer ")
    end

    it "returns 401 without a token" do
      post "/auth/refresh", headers: { "Content-Type" => "application/json" }
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
