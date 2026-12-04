# Viewer TLS is the CloudFront default certificate. Origin traffic is HTTP and
# the ALB security group admits only the CloudFront origin-facing prefix list.

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_origin_request_policy" "all_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_cloudfront_response_headers_policy" "security" {
  name = "Managed-SecurityHeadersPolicy"
}

# resource "aws_cloudfront_distribution" "this" {
#   enabled         = true
#   comment         = "${var.name} cell gateway"
#   price_class     = "PriceClass_All"
#   http_version    = "http2"
#   is_ipv6_enabled = false
#
#   origin {
#     domain_name = aws_lb.this.dns_name
#     origin_id   = "alb"
#
#     custom_origin_config {
#       http_port              = 80
#       https_port             = 443
#       origin_protocol_policy = "http-only"
#       origin_ssl_protocols   = ["TLSv1.2"]
#     }
#   }
#
#   default_cache_behavior {
#     target_origin_id           = "alb"
#     viewer_protocol_policy     = "redirect-to-https"
#     allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
#     cached_methods             = ["GET", "HEAD"]
#     compress                   = true
#     cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
#     origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_except_host.id
#     response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
#   }
#
#   ordered_cache_behavior {
#     path_pattern               = "/stylesheets/*"
#     target_origin_id           = "alb"
#     viewer_protocol_policy     = "redirect-to-https"
#     allowed_methods            = ["GET", "HEAD"]
#     cached_methods             = ["GET", "HEAD"]
#     compress                   = true
#     cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
#     response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
#   }
#
#   ordered_cache_behavior {
#     path_pattern               = "/images/*"
#     target_origin_id           = "alb"
#     viewer_protocol_policy     = "redirect-to-https"
#     allowed_methods            = ["GET", "HEAD"]
#     cached_methods             = ["GET", "HEAD"]
#     compress                   = true
#     cache_policy_id            = data.aws_cloudfront_cache_policy.optimized.id
#     response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
#   }
#
#   ordered_cache_behavior {
#     path_pattern               = "/api/*"
#     target_origin_id           = "alb"
#     viewer_protocol_policy     = "redirect-to-https"
#     allowed_methods            = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
#     cached_methods             = ["GET", "HEAD"]
#     compress                   = true
#     cache_policy_id            = data.aws_cloudfront_cache_policy.disabled.id
#     origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_except_host.id
#     response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
#   }
#
#   restrictions {
#     geo_restriction {
#       restriction_type = "none"
#     }
#   }
#
#   viewer_certificate {
#     cloudfront_default_certificate = true
#   }
#
#   tags = var.tags
# }
