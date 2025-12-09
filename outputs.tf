output "openvpn_a_ip" { value = aws_instance.openvpn_instance_a.public_ip }
output "openvpn_b_ip" { value = aws_instance.openvpn_instance_b.public_ip }
output "ec2_a_private_ip" { value = aws_instance.ec2_instance_a.private_ip }
output "ec2_b_private_ip" { value = aws_instance.ec2_instance_b.private_ip }
output "nat_instance_ip" { value = aws_instance.nat_instance.public_ip }
output "grafana_alb_dns_name" { value = aws_lb.grafana_alb.dns_name }
output "eks_cluster_name" { value = aws_eks_cluster.eks_cluster.name }
output "eks_cluster_endpoint" { value = aws_eks_cluster.eks_cluster.endpoint }