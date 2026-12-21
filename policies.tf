resource "vault_policy" "admin" {
  name = "admin-policy"

  policy = <<-EOT
    # Manage KV secrets
    path "secret/*" {
      capabilities = ["create", "read", "update", "delete", "list", "sudo"]
    }

    # Allow SSH signing - ONLY default-user role
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/sign/default-user" {
      capabilities = ["create", "update"]
    }
    %{endfor~}

    # Issue and revoke the hermes-ssh AppRole credential (hermes.tf).
    path "auth/approle/role/hermes-ssh/role-id" {
      capabilities = ["read"]
    }

    path "auth/approle/role/hermes-ssh/secret-id" {
      capabilities = ["update", "list"]
    }

    path "auth/approle/role/hermes-ssh/secret-id-accessor/destroy" {
      capabilities = ["update"]
    }

    # Allow reading the SSH CA public key
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/config/ca" {
      capabilities = ["read"]
    }
    %{endfor~}

    # Allow listing SSH roles (read-only)
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/roles/*" {
      capabilities = ["list", "read"]
    }
    %{endfor~}

    # Token management
    path "auth/token/lookup-self" {
      capabilities = ["read"]
    }

    path "auth/token/renew-self" {
      capabilities = ["update"]
    }

    path "identity/entity/name/{{identity.entity.name}}" {
      capabilities = ["read"]
    }

    path "identity/entity/id/{{identity.entity.id}}" {
      capabilities = ["read"]
    }

    # UI access
    path "identity/*" {
      capabilities = ["create", "read", "update", "delete", "list"]
    }

    path "sys/auth" {
      capabilities = ["read"]
    }

    path "sys/mounts" {
      capabilities = ["read", "list"]
    }

    path "sys/health" {
      capabilities = ["read"]
    }
  EOT
}

data "vault_identity_entity" "sasha" {
  alias_name           = "sasha"
  alias_mount_accessor = "auth_oidc_e4166ac3"
}

resource "vault_identity_entity_policies" "sasha" {
  entity_id = data.vault_identity_entity.sasha.id
  policies  = [vault_policy.admin.name]
  exclusive = false
}

resource "vault_policy" "ssh_root_role" {
  name = "ssh-root-role"

  policy = <<-EOT
    # Allow signing with root-role only
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/sign/root-role" {
      capabilities = ["create", "update"]
    }
    %{endfor~}

    # Allow listing roles to see what's available
    %{for m in keys(local.ssh_signer_mounts)~}
    path "${m}/roles/*" {
      capabilities = ["read", "list"]
    }
    %{endfor~}
  EOT
}

# Control Group helper policy (response-wrapping unwrap + control-group cubbyhole).
resource "vault_policy" "control_group" {
  name = "control-group"

  policy = <<-EOT
    path "cubbyhole/control-group" {
        capabilities = ["update", "create", "read"]
    }

    path "sys/wrapping/unwrap" {
        capabilities = ["update"]
    }
  EOT
}
