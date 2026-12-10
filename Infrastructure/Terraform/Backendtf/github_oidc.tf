variable "github_oidc" {
  description = "Integrazione GitHub Actions per verificare l'accesso al backend del laboratorio."
  type = object({
    create_provider   = optional(bool, true)
    immutable_subject = optional(bool, false)
  })
  default = null
}

locals {
  github_oidc_enabled  = var.github_oidc != null
  github_oidc_url      = "https://token.actions.githubusercontent.com"
  github_oidc_issuer   = "token.actions.githubusercontent.com"
  github_oidc_audience = "sts.amazonaws.com"
  github_repository    = try(var.github_oidc.immutable_subject, false) ? "JaniceBrun@254713976/Progetto_Lab_Integrato@1436880891" : "JaniceBrun/Progetto_Lab_Integrato"
  github_state_key     = "${var.state_key_prefix}/terraform.tfstate"
}

resource "aws_iam_openid_connect_provider" "github" {
  count = try(var.github_oidc.create_provider, false) ? 1 : 0

  url            = local.github_oidc_url
  client_id_list = [local.github_oidc_audience]
}

data "aws_iam_openid_connect_provider" "github" {
  count = local.github_oidc_enabled && !try(var.github_oidc.create_provider, false) ? 1 : 0

  url = local.github_oidc_url
}

data "aws_iam_policy_document" "github_backend_check_trust" {
  count = local.github_oidc_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type = "Federated"
      identifiers = concat(
        aws_iam_openid_connect_provider.github[*].arn,
        data.aws_iam_openid_connect_provider.github[*].arn,
      )
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_issuer}:aud"
      values   = [local.github_oidc_audience]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.github_oidc_issuer}:sub"
      values   = ["repo:${local.github_repository}:ref:refs/heads/dev"]
    }
  }
}

resource "aws_iam_role" "github_backend_check" {
  count = local.github_oidc_enabled ? 1 : 0

  name               = "${var.project}-${var.environment}-github-backend-check"
  assume_role_policy = data.aws_iam_policy_document.github_backend_check_trust[0].json
}

data "aws_iam_policy_document" "github_backend_check" {
  count = local.github_oidc_enabled ? 1 : 0

  statement {
    sid       = "ListStateKeyPrefix"
    actions   = ["s3:ListBucket"]
    resources = [module.state_bucket.bucket_arn]

    condition {
      test     = "StringEquals"
      variable = "s3:prefix"
      values   = [local.github_state_key]
    }
  }
}

resource "aws_iam_role_policy" "github_backend_check" {
  count = local.github_oidc_enabled ? 1 : 0

  name   = "verify-terraform-backend"
  role   = aws_iam_role.github_backend_check[0].name
  policy = data.aws_iam_policy_document.github_backend_check[0].json
}

output "github_aws_backend_check_variables" {
  description = "Variabili del workflow GitHub Actions per verificare il backend AWS."
  value = local.github_oidc_enabled ? {
    AWS_ROLE_ARN     = aws_iam_role.github_backend_check[0].arn
    AWS_REGION       = var.aws_region
    AWS_STATE_BUCKET = module.state_bucket.bucket_id
    AWS_STATE_KEY    = local.github_state_key
  } : null
}
