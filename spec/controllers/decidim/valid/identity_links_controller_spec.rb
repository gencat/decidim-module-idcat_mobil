# frozen_string_literal: true

require "spec_helper"

describe Decidim::Valid::IdentityLinksController do
  routes { Decidim::Core::Engine.routes }

  let(:organization) { create(:organization) }
  let(:user) { create(:user, :admin, :confirmed, organization:) }
  let(:token) { Decidim::Valid::IdentityLink.issue!(user) }

  before do
    request.env["decidim.current_organization"] = organization
    request.host = organization.host
  end

  it "sends purpose-bound instructions without disclosing whether an account exists" do
    expect { post :create, params: { identity_link: { email: user.email } } }
      .to have_enqueued_mail(Decidim::Valid::IdentityLinkMailer, :link).with(user, kind_of(String))
    eligible_notice = flash[:notice]

    expect { post :create, params: { identity_link: { email: "missing@example.org" } } }
      .not_to have_enqueued_mail(Decidim::Valid::IdentityLinkMailer)
    expect(flash[:notice]).to eq(eligible_notice)
    expect(response).to redirect_to("/valid/identity_link/new")
  end

  it "does not let an email-scanner GET consume the token or open a session" do
    get :show, params: { token: }
    expect(response).to be_successful
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.headers["Referrer-Policy"]).to eq("strict-origin")
    expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]).to be_nil
    expect(Decidim::Valid::IdentityLink.mailbox_user(token, organization)).to eq(user)

    patch :update, params: { token: }
    expect(response).to redirect_to("/valid/identity_link/authenticate")
    expect(session[Decidim::Valid::IdentityLink::SESSION_KEY]["user_id"]).to eq(user.id)
    expect(controller.current_user).to be_nil
    expect(user.identities).to be_empty
  end

  it "requires a CSRF-protected continuation" do
    allow(controller).to receive(:protect_against_forgery?).and_return(true)

    expect { patch :update, params: { token: } }.to raise_error(ActionController::InvalidAuthenticityToken)
    expect(user.reload.extended_data.dig(Decidim::Valid::IdentityLink::DATA_KEY, "approval_digest")).to be_nil
  end

  it "renders a real linking email for the intended organization without certificate data" do
    mail = Decidim::Valid::IdentityLinkMailer.link(user, token)

    expect(mail.to).to eq([user.email])
    expect(mail.body.encoded).to include(organization.host)
    expect(mail.body.encoded).to include("/valid/identity_link?token=")
  end
end
