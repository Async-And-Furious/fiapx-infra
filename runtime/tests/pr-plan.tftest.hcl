variables {
  hml_account_id = "000000000000"
}

mock_provider "aws" {}

run "synthetic_runtime_plan" {
  command = plan

  assert {
    condition     = local.prefix == "fiapx-hml"
    error_message = "The runtime plan must use the HML naming convention."
  }
}
