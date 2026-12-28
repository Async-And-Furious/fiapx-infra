variables {
  hml_account_id = "000000000000"
}

mock_provider "aws" {
  override_data {
    target = data.aws_cognito_user_pools.fiapx
    values = {
      arns = ["arn:aws:cognito-idp:us-east-2:000000000000:userpool/us-east-2_teste"]
    }
  }
}

run "synthetic_runtime_plan" {
  command = plan

  assert {
    condition     = local.prefix == "fiapx-hml"
    error_message = "The runtime plan must use the HML naming convention."
  }

  assert {
    condition = alltrue([
      for role in aws_iam_role.pod :
      jsondecode(role.assume_role_policy).Statement[0].Principal.Service == "pods.eks.amazonaws.com"
      && toset(jsondecode(role.assume_role_policy).Statement[0].Action) == toset(["sts:AssumeRole", "sts:TagSession"])
    ])
    error_message = "Pod Identity roles must trust only pods.eks.amazonaws.com with AssumeRole and TagSession."
  }

  assert {
    condition = alltrue(flatten([
      for policy in aws_iam_role_policy.pod : [
        for statement in jsondecode(policy.policy).Statement :
        !contains(flatten([statement.Resource]), "*")
      ]
    ]))
    error_message = "Pod Identity policies must not use Resource \"*\"."
  }

  assert {
    condition = alltrue([
      for statement in jsondecode(aws_iam_role_policy.pod["video-worker"].policy).Statement :
      !contains(flatten([statement.Action]), "sqs:SendMessage")
      || flatten([statement.Resource]) == ["arn:aws:sqs:us-east-2:000000000000:fiapx-hml-video-results"]
    ])
    error_message = "The worker may send messages only to the results queue."
  }
}
