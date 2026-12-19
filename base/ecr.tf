module "ecr" {
  for_each = toset(["video-api", "video-worker"])
  source   = "./modules/ecr"

  name = "${local.prefix}-${each.key}"
}
