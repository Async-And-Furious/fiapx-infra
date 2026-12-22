variables {
  hml_account_id          = "000000000000"
  ses_sender_email        = "ci@example.invalid"
  newrelic_account_id     = "1"
  newrelic_aws_account_id = "000000000001"
}

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    override_during = plan
    defaults = {
      account_id = "000000000000"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "synthetic_base_plan" {
  command = plan

  assert {
    condition     = aws_s3_bucket.videos.bucket == "fiapx-hml-videos-${var.hml_account_id}"
    error_message = "The planned video bucket must use the synthetic account ID."
  }
}
