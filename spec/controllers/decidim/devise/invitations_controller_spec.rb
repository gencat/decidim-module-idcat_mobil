# frozen_string_literal: true

require "spec_helper"

describe Decidim::Devise::InvitationsController do
  routes { Decidim::Core::Engine.routes }

  let(:organization) { create(:organization) }
  let(:user) do
    Decidim::User.invite!(
      email: "invited@example.org", name: "Invited Admin", nickname: "invited_admin",
      organization:, admin: true
    ) { |invited| invited.skip_invitation = true }
  end
  let(:invitation_params) do
    {
      user: {
        invitation_token: user.raw_invitation_token, nickname: user.nickname,
        password: "Compl3x-Cert1ficate!Pass", password_confirmation: "Compl3x-Cert1ficate!Pass", tos_agreement: "1"
      }
    }
  end

  before do
    request.env["decidim.current_organization"] = organization
    request.env["devise.mapping"] = Devise.mappings[:user]
    request.host = organization.host
    allow(Decidim::User).to receive(:allow_insecure_sign_in_after_accept).and_return(true)
  end

  it "accepts the invitation and establishes linking approval without automatic administrator sign-in" do
    put :update, params: invitation_params

    expect(user.reload).to be_invitation_accepted
    expect(controller.current_user).to be_nil
    expect(user).to be_admin
    expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]["user_id"]).to eq(user.id)
    expect(response).to redirect_to("/valid/identity_link/authenticate")
  end

  it "requires certificate login without relinking an existing identity" do
    create(:identity, user:, provider: "idcat_mobil")
    put :update, params: invitation_params

    expect(user.reload).to be_invitation_accepted
    expect(controller.current_user).to be_nil
    expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
    expect(response).to redirect_to("/users/sign_in")
  end

  it "preserves core invitation auto-sign-in when mandatory certificate login is disabled" do
    allow(Decidim::Valid).to receive(:admin_certificate_login_required).and_return(false)
    put :update, params: invitation_params

    expect(user.reload).to be_invitation_accepted
    expect(controller.current_user).to eq(user)
    expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
  end
end
