# Hermes Agent (LLM agent on bork) SSH access.
#
# A root-only timer on bork logs in with the hermes-ssh AppRole and signs
# the agent's public key with the hermes role below. The agent never holds
# a Vault credential; it only ever sees a 1h certificate.

resource "vault_auth_backend" "approle" {
  type = "approle"
  path = "approle"
}

# Certificates for the "hermes" account only: hosts map the principal to
# the local user of the same name. No forwarding, ed25519 keys only.
resource "vault_ssh_secret_backend_role" "hermes" {
  for_each = local.ssh_signer_mounts

  backend  = each.value
  name     = "hermes"
  key_type = "ca"

  allow_user_certificates = true
  allowed_users           = "hermes"
  default_user            = "hermes"
  allowed_extensions      = "permit-pty"
  default_extensions      = { "permit-pty" = "" }

  allowed_user_key_config {
    type    = "ed25519"
    lengths = [0]
  }

  ttl                 = "3600"
  max_ttl             = "14400"
  not_before_duration = "30"
}

moved {
  from = vault_ssh_secret_backend_role.hermes
  to   = vault_ssh_secret_backend_role.hermes["ssh-client-signer"]
}

resource "vault_policy" "hermes_ssh_sign" {
  name = "hermes-ssh-sign"

  policy = <<-EOT
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/sign/hermes" {
      capabilities = ["create", "update"]
    }
    %{endfor~}
  EOT
}

# Short-lived tokens: the timer signs once per run and exits.
resource "vault_approle_auth_backend_role" "hermes_ssh" {
  backend        = vault_auth_backend.approle.path
  role_name      = "hermes-ssh"
  token_policies = [vault_policy.hermes_ssh_sign.name]
  token_ttl      = 300
  token_max_ttl  = 600
}
