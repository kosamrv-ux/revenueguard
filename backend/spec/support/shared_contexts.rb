# frozen_string_literal: true

# Shared RSpec contexts for common test scenarios.

# Sets up an authenticated organization context (owner by default).
# Usage: include_context "authenticated org"
RSpec.shared_context "authenticated org" do
  let(:organization) { create(:organization) }
  let(:user)         { create(:user) }
  let(:membership)   { create(:membership, user: user, organization: organization, role: "owner", accepted_at: Time.current) }
  let(:headers)      { auth_headers_for(user) }

  before { membership }
end

# Authenticated as analyst
RSpec.shared_context "authenticated analyst" do
  let(:organization) { create(:organization) }
  let(:user)         { create(:user) }
  let(:membership)   { create(:membership, user: user, organization: organization, role: "analyst", accepted_at: Time.current) }
  let(:headers)      { auth_headers_for(user) }

  before { membership }
end

# Authenticated as viewer
RSpec.shared_context "authenticated viewer" do
  let(:organization) { create(:organization) }
  let(:user)         { create(:user) }
  let(:membership)   { create(:membership, user: user, organization: organization, role: "viewer", accepted_at: Time.current) }
  let(:headers)      { auth_headers_for(user) }

  before { membership }
end
