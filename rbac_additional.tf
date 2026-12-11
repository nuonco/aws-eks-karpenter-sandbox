# Extra RBAC roles from var.additional_rbac_roles, bound to IAM identities
# (GCP service account emails as users, EKS access entry kubernetes groups).
locals {
  additional_rbac_subjects = {
    for name, role in var.additional_rbac_roles : name => concat(
      [for u in role.users : { kind = "User", name = u, apiGroup = "rbac.authorization.k8s.io" } if u != ""],
      [for g in role.groups : { kind = "Group", name = g, apiGroup = "rbac.authorization.k8s.io" } if g != ""],
    )
  }

  additional_rbac_namespaced = merge([
    for name, role in var.additional_rbac_roles : {
      for ns, rules in role.namespaced_rules : "${ns}/${name}" => {
        name      = name
        namespace = ns
        rules     = [for r in rules : { for k, v in r : k => v if v != null }]
      }
    }
  ]...)

  additional_rbac_cluster = {
    for name, role in var.additional_rbac_roles : name => [for r in role.cluster_rules : { for k, v in r : k => v if v != null }]
    if length(role.cluster_rules) > 0
  }
}

resource "kubectl_manifest" "additional_rbac_role" {
  provider = kubectl.main
  for_each = local.additional_rbac_namespaced

  yaml_body = yamlencode({
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "Role"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    rules = each.value.rules
  })

  depends_on = [kubectl_manifest.namespaces]
}

resource "kubectl_manifest" "additional_rbac_role_binding" {
  provider = kubectl.main
  for_each = { for k, v in local.additional_rbac_namespaced : k => v if length(local.additional_rbac_subjects[v.name]) > 0 }

  yaml_body = yamlencode({
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "RoleBinding"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
    }
    subjects = local.additional_rbac_subjects[each.value.name]
    roleRef = {
      kind     = "Role"
      name     = each.value.name
      apiGroup = "rbac.authorization.k8s.io"
    }
  })

  depends_on = [kubectl_manifest.additional_rbac_role]
}

resource "kubectl_manifest" "additional_rbac_cluster_role" {
  provider = kubectl.main
  for_each = local.additional_rbac_cluster

  yaml_body = yamlencode({
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "ClusterRole"
    metadata = {
      name = each.key
    }
    rules = each.value
  })

  depends_on = [kubectl_manifest.namespaces]
}

resource "kubectl_manifest" "additional_rbac_cluster_role_binding" {
  provider = kubectl.main
  for_each = { for k, v in local.additional_rbac_cluster : k => v if length(local.additional_rbac_subjects[k]) > 0 }

  yaml_body = yamlencode({
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "ClusterRoleBinding"
    metadata = {
      name = each.key
    }
    subjects = local.additional_rbac_subjects[each.key]
    roleRef = {
      kind     = "ClusterRole"
      name     = each.key
      apiGroup = "rbac.authorization.k8s.io"
    }
  })

  depends_on = [kubectl_manifest.additional_rbac_cluster_role]
}
