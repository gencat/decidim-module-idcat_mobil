# frozen_string_literal: true

require "spec_helper"

describe Decidim::Verifications::ValidHandler do
  subject(:handler) { Decidim::AuthorizationHandler.handler_for("valid", oauth_data:).tap(&:valid_authentication?) }

  let(:user) { create(:user) }
  let(:identity) { create(:identity, user:, provider: "idcat_mobil", uid: "example-uid") }
  let(:oauth_data) do
    {
      user_id: user.id, identity_id: identity.id, provider: identity.provider, uid: identity.uid,
      raw_data: {
        provider: identity.provider, uid: identity.uid, credentials: { token: "not-for-storage" },
        extra: { method: "certificat", status: "ok" }
      }
    }
  end

  it "accepts a certificate and does not retain access tokens in metadata" do
    expect(handler).to be_valid
    expect(handler.metadata.dig(:raw_data, :credentials)).to be_nil
  end

  it "preserves mobile verification" do
    oauth_data[:raw_data][:extra][:method] = "idcatmobil"
    expect(handler).to be_valid
  end

  it "rejects unknown methods and absent status" do
    oauth_data[:raw_data][:extra] = { method: "other_certificate" }
    expect(handler).not_to be_valid
  end

  it "rejects evidence for a different UID" do
    oauth_data[:raw_data][:uid] = "different-uid"
    expect(handler).not_to be_valid
  end

  it "rejects an identity belonging to another user" do
    oauth_data[:identity_id] = create(:identity).id
    expect(handler).not_to be_valid
  end

  it "does not grant authorization from browser-mapped OAuth data without the trusted job boundary" do
    untrusted = Decidim::AuthorizationHandler.handler_for("valid", oauth_data:, authentication_checked: true)

    expect { Decidim::Verifications::AuthorizeUser.call(untrusted, user.organization) }
      .not_to(change { Decidim::Authorization.where(user:, name: "valid").count })
    expect(untrusted).not_to be_valid
  end
end
