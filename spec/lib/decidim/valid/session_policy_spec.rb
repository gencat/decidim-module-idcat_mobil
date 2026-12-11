# frozen_string_literal: true

require "spec_helper"

describe Decidim::Valid::SessionPolicy do
  let(:user) { create(:user, :confirmed) }
  let!(:identity) { create(:identity, user:, provider: "idcat_mobil", uid: "certificate-test-uid") }
  let(:raw_data) { { provider: "idcat_mobil", uid: identity.uid, extra: { method: "certificat", status: "ok" } } }
  let(:environment) do
    Rack::MockRequest.env_for("/").merge(
      "rack.session" => {}, "rack.session.options" => {}, "decidim.current_organization" => user.organization
    )
  end
  let(:warden) do
    Warden::Proxy.new(environment, Warden::Manager.new(nil, &Devise.warden_config))
  end

  def authenticate(method = "certificat")
    raw_data[:extra][:method] = method
    environment[Decidim::Valid::Authentication::REQUEST_KEY] = raw_data
    warden.set_user(user, scope: :user, event: :authentication)
  end

  it "requires fresh certificate authentication after promotion unless the session already has certificate proof" do
    authenticate("idcatmobil")
    user.update!(admin: true)
    expect { described_class.enforce!(user, warden, scope: :user, event: :fetch) }.to throw_symbol(:warden)
    expect(warden.user(:user)).to be_nil

    authenticate
    expect { described_class.enforce!(user, warden, scope: :user, event: :fetch) }.not_to throw_symbol
  end

  it "rejects existing administrator sessions and remember-me authentication without current proof" do
    user.update!(admin: true)
    create(:authorization, user:, name: "valid", unique_id: identity.uid)

    expect { warden.set_user(user, scope: :user, event: :authentication) }.to throw_symbol(:warden)
    expect(warden.user(:user)).to be_nil
  end

  it "does not carry proof across logout or another authentication method" do
    authenticate
    expect(warden.session(:user)[Decidim::Valid::Authentication::SESSION_KEY]).to be_present
    authenticate("idcatmobil")
    expect(warden.session(:user)[Decidim::Valid::Authentication::SESSION_KEY]).to be_nil
    authenticate
    warden.logout(:user)
    environment.delete(Decidim::Valid::Authentication::REQUEST_KEY)

    warden.set_user(user, scope: :user, event: :authentication)
    expect(warden.session(:user)[Decidim::Valid::Authentication::SESSION_KEY]).to be_nil
  end

  it "rejects proof for another account or organization" do
    authenticate
    user.update!(admin: true)
    warden.session(:user)[Decidim::Valid::Authentication::SESSION_KEY]["organization_id"] = -1

    expect { described_class.enforce!(user, warden, scope: :user, event: :fetch) }.to throw_symbol(:warden)

    authenticate
    environment["decidim.current_organization"] = create(:organization)
    expect { described_class.enforce!(user, warden, scope: :user, event: :fetch) }.to throw_symbol(:warden)
  end

  it "restores ordinary administrator routes only while disabled" do
    user.update!(admin: true)
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    warden.set_user(user, scope: :user, event: :authentication)
    expect(warden.user(:user)).to eq(user)
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(true)

    expect { described_class.enforce!(user, warden, scope: :user, event: :fetch) }.to throw_symbol(:warden)
  end
end
