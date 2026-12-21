mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_cognito_user_pool" {
    override_during = plan
    defaults = {
      id = "us-east-2_mockpool"
    }
  }

  mock_resource "aws_cognito_user_pool_client" {
    override_during = plan
    defaults = {
      id = "mockclient"
    }
  }
}

variables {
  ses_sender_email    = "test@example.invalid"
  newrelic_account_id = "123456"
}

run "cognito_base" {
  command = plan

  assert {
    condition = (
      aws_cognito_user_pool.fiapx.username_attributes == toset(["email"]) &&
      aws_cognito_user_pool.fiapx.auto_verified_attributes == toset(["email"]) &&
      !aws_cognito_user_pool.fiapx.username_configuration[0].case_sensitive &&
      anytrue([for attribute in aws_cognito_user_pool.fiapx.schema : attribute.name == "email" && attribute.required]) &&
      contains(aws_cognito_user_pool.fiapx.user_attribute_update_settings[0].attributes_require_verification_before_update, "email")
    )
    error_message = "O e-mail deve ser obrigatório, verificado e aceito no login sem distinção de maiúsculas."
  }

  assert {
    condition     = !aws_cognito_user_pool.fiapx.admin_create_user_config[0].allow_admin_create_user_only
    error_message = "O User Pool deve preservar o autocadastro conforme a ADR-0005."
  }

  assert {
    condition = (
      aws_cognito_user_pool.fiapx.password_policy[0].minimum_length == 8 &&
      aws_cognito_user_pool.fiapx.password_policy[0].require_lowercase &&
      aws_cognito_user_pool.fiapx.password_policy[0].require_uppercase &&
      aws_cognito_user_pool.fiapx.password_policy[0].require_numbers &&
      aws_cognito_user_pool.fiapx.password_policy[0].require_symbols
    )
    error_message = "A senha deve exigir ao menos 8 caracteres, com maiúscula, minúscula, número e símbolo."
  }

  assert {
    condition = (
      !aws_cognito_user_pool_client.cli.generate_secret &&
      aws_cognito_user_pool_client.cli.user_pool_id == "us-east-2_mockpool" &&
      aws_cognito_user_pool_client.cli.explicit_auth_flows == toset(["ALLOW_USER_PASSWORD_AUTH"]) &&
      aws_cognito_user_pool_client.cli.prevent_user_existence_errors == "ENABLED"
    )
    error_message = "O app client deve pertencer ao User Pool e permitir login por senha sem segredo nem indicação de usuário inexistente."
  }

  assert {
    condition = (
      output.cognito_user_pool_id == "us-east-2_mockpool" &&
      output.cognito_user_pool_client_id == "mockclient"
    )
    error_message = "As saídas devem identificar o User Pool e o app client."
  }
}
