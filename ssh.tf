# SSH client-cert signing (the CAs that sign SSH user certs for *.starnix.net).
#
# Two mounts during the RSA -> Ed25519 rotation (Home plan
# docs/superpowers/plans/2026-12-21-ssh-ca-ed25519.md):
#   ssh-client-signer          RSA 4096 CA, retiring. Its key was generated
#                              in Vault before Terraform; it is not managed
#                              here and cannot be exported.
#   ssh-client-signer-ed25519  Ed25519 CA, current. Generated inside OpenBao
#                              by vault_ssh_secret_backend_ca below; the
#                              private key never leaves OpenBao or enters
#                              state.
# Both mounts carry the same three roles (local.ssh_signer_mounts), so the
# role bodies cannot drift. admin-policy grants sign/default-user; the
# ssh-root-role policy (breakglass OIDC group) grants sign/root-role;
# hermes-ssh-sign grants sign/hermes.

locals {
  ssh_signer_mounts = {
    "ssh-client-signer"         = vault_mount.ssh_client_signer.path
    "ssh-client-signer-ed25519" = vault_mount.ssh_client_signer_ed25519.path
  }
}

resource "vault_mount" "ssh_client_signer" {
  path = "ssh-client-signer"
  type = "ssh"
}

import {
  to = vault_mount.ssh_client_signer
  id = "ssh-client-signer"
}

resource "vault_mount" "ssh_client_signer_ed25519" {
  path = "ssh-client-signer-ed25519"
  type = "ssh"
}

# Replacing this resource generates a new CA key and every host stops
# trusting every certificate. Rotate with a new mount instead.
resource "vault_ssh_secret_backend_ca" "ed25519" {
  backend              = vault_mount.ssh_client_signer_ed25519.path
  generate_signing_key = true
  key_type             = "ed25519"

  lifecycle {
    prevent_destroy = true
  }
}

# Break-glass: sign a cert with principal "root". 1h default, 4h cap.
resource "vault_ssh_secret_backend_role" "root_role" {
  for_each = local.ssh_signer_mounts

  backend  = each.value
  name     = "root-role"
  key_type = "ca"

  allow_user_certificates = true
  allowed_users           = "root"
  default_extensions      = { "permit-pty" = "" }

  ttl                 = "3600"
  max_ttl             = "14400"
  not_before_duration = "30"
}

moved {
  from = vault_ssh_secret_backend_role.root_role
  to   = vault_ssh_secret_backend_role.root_role["ssh-client-signer"]
}

# Everyday login: users may only sign a cert for their own username, pinned to
# the OIDC alias name via templating (mount accessor auth_oidc_e4166ac3).
# 8h matches gcert's default TTL.
resource "vault_ssh_secret_backend_role" "default_user" {
  for_each = local.ssh_signer_mounts

  backend  = each.value
  name     = "default-user"
  key_type = "ca"

  allow_user_certificates = true
  allowed_users           = "{{identity.entity.aliases.auth_oidc_e4166ac3.name}}"
  allowed_users_template  = true
  default_extensions = {
    "permit-pty"     = ""
    "permit-user-rc" = ""
    # permit-port-forwarding lets these certs be used as an SSH jump host
    # (ProxyJump / ssh -J / -W), e.g. reaching a bhyve VM on a host-only bridge.
    "permit-port-forwarding" = ""
  }

  ttl                 = "28800"
  max_ttl             = "28800"
  not_before_duration = "30"
}

moved {
  from = vault_ssh_secret_backend_role.default_user
  to   = vault_ssh_secret_backend_role.default_user["ssh-client-signer"]
}
