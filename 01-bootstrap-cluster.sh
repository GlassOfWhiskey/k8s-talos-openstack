#!/bin/bash

set -euo pipefail

SCRIPT_DIRECTORY="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

source "${SCRIPT_DIRECTORY}/config.sh"

echo "Creating internal security group"
openstack security group create internal
INTERNAL_SECURITY_GROUP_ID=$(openstack security group show -f json internal | jq -r '.id')
openstack security group rule create internal --protocol icmp --remote-group "${INTERNAL_SECURITY_GROUP_ID}"
openstack security group rule create internal --protocol tcp --dst-port 1:65535 --remote-group "${INTERNAL_SECURITY_GROUP_ID}"
openstack security group rule create internal --protocol udp --dst-port 1:65535 --remote-group "${INTERNAL_SECURITY_GROUP_ID}"
echo "Created internal security group"

echo "Creating kubernetes security group"
openstack security group create kubernetes
openstack security group rule create kubernetes --protocol tcp --dst-port 6443
echo "Created kubernetes security group"

echo "Creating talosctl security group"
openstack security group create talosctl
openstack security group rule create talosctl --protocol tcp --dst-port 50000
echo "Created talosctl security group"

echo "Creating talos-control-plane loadbalancer"
openstack loadbalancer create   \
    --wait                      \
    --name talos-control-plane  \
    --vip-subnet-id "${INTERNAL_SUBNET_ID}"
echo "Created talos-control-plane loadbalancer"

echo "Configuring the talos-control-plane k8s listener"
openstack loadbalancer listener create      \
    --wait                                  \
    --name talos-control-plane-k8s-listener \
    --protocol TCP                          \
    --protocol-port 6443                    \
    talos-control-plane
openstack loadbalancer pool create              \
    --wait                                      \
    --name talos-control-plane-k8s-pool         \
    --lb-algorithm ROUND_ROBIN                  \
    --listener talos-control-plane-k8s-listener \
    --protocol TCP
openstack loadbalancer healthmonitor create \
    --wait                                  \
    --delay 5                               \
    --max-retries 4                         \
    --timeout 5                             \
    --type TCP                              \
    talos-control-plane-k8s-pool
echo "Configured the talos-control-plane k8s listener"
echo "Configuring the talos-control-plane talsoctl listener"
openstack loadbalancer listener create              \
    --wait                                          \
    --name talos-control-plane-talosctl-listener    \
    --protocol TCP                                  \
    --protocol-port 50000                           \
    talos-control-plane
openstack loadbalancer pool create                      \
    --wait                                              \
    --name talos-control-plane-talosctl-pool            \
    --lb-algorithm ROUND_ROBIN                          \
    --listener talos-control-plane-talosctl-listener    \
    --protocol TCP
openstack loadbalancer healthmonitor create \
    --wait                                  \
    --delay 5                               \
    --max-retries 4                         \
    --timeout 5                             \
    --type TCP                              \
    talos-control-plane-talosctl-pool
echo "Configured the talos-control-plane talosctl listener"

echo "Assigning public address to talos-control-plane loadbalancer"
LB_PORT_ID=$(openstack loadbalancer show -f json talos-control-plane | jq -r '.vip_port_id')
LB_PUBLIC_ADDRESS=$(openstack floating ip create -f json --port "${LB_PORT_ID}" "${PUBLIC_NETWORK_ID}" | jq -r '.name')
echo "Assigned public address ${LB_PUBLIC_ADDRESS} to talos-control-plane loadbalancer"

# Disable CNI and kube-proxy
cat <<EOF >> "${SCRIPT_DIRECTORY}/cni-patch.yaml"
cluster:
  network:
    cni:
      name: none 
  proxy:
    disabled: true
EOF

# Load balancer patch
cat <<EOF >> "${SCRIPT_DIRECTORY}/lb-patch.yaml"
machine:
  certSANs:
    - ${LB_PUBLIC_ADDRESS}
EOF

echo "Create Talos configuration"
talosctl gen config "${OS_PROJECT_NAME}"                        \
    "https://${LB_PUBLIC_ADDRESS}:6443"                         \
    --config-patch "@${SCRIPT_DIRECTORY}/cni-patch.yaml"        \
    --config-patch "@${SCRIPT_DIRECTORY}/lb-patch.yaml"
echo "Created Talos configuration"

# Remove all previous patch files
rm -f "${SCRIPT_DIRECTORY}/cni-patch.yaml"
rm -f "${SCRIPT_DIRECTORY}/lb-patch.yaml"

for i in $(seq 1 ${CONTROL_PLANE_NODES}); do
    echo "Creating talos-control-plane-${i} port"
    openstack port create                   \
        --network "${INTERNAL_NETWORK_ID}"  \
        --security-group internal           \
        --security-group kubernetes         \
        --security-group talosctl           \
        "talos-control-plane-${i}"
    PORT_ADDRESS=$(openstack port show -f json "talos-control-plane-${i}" | jq -r '.fixed_ips[].ip_address')
    openstack loadbalancer member create        \
        --subnet-id "${INTERNAL_SUBNET_ID}"     \
        --address "${PORT_ADDRESS}"             \
        --protocol-port 6443                    \
        talos-control-plane-k8s-pool
    openstack loadbalancer member create        \
        --subnet-id "${INTERNAL_SUBNET_ID}"     \
        --address "${PORT_ADDRESS}"             \
        --protocol-port 50000                   \
        talos-control-plane-talosctl-pool
    echo "Created talos-control-plane-${i} port with address ${PORT_ADDRESS}"

    echo "Creating talos-control-plane-${i} server"
    openstack server create "talos-control-plane-${i}"      \
        --flavor "${CONTROL_PLANE_FLAVOR}"                  \
        --nic "port-id=talos-control-plane-${i}"            \
        --image "${TALOS_IMAGE}"                            \
        --user-data "${SCRIPT_DIRECTORY}/controlplane.yaml"
    echo "Created talos-control-plane-${i} server"
done

for i in $(seq 1 "${WORKER_NODES}"); do
    echo "Creating talos-worker-${i} server"
    openstack server create "talos-worker-${i}"         \
        --flavor "${WORKER_FLAVOR}"                     \
        --network "${INTERNAL_NETWORK_ID}"              \
        --image "${TALOS_IMAGE}"                        \
        --security-group internal                       \
        --user-data "${SCRIPT_DIRECTORY}/worker.yaml"
    echo "Created talos-worker-${i} server"
done

echo "Bootstrapping Etcd"
talosctl --talosconfig "${SCRIPT_DIRECTORY}/talosconfig" config endpoint "${LB_PUBLIC_ADDRESS}"
talosctl --talosconfig "${SCRIPT_DIRECTORY}/talosconfig" config node "${LB_PUBLIC_ADDRESS}"
until talosctl --talosconfig "${SCRIPT_DIRECTORY}/talosconfig" bootstrap; do
    echo "..."
    sleep 1
done
echo "Bootstrapped Etcd"

echo "Retrieve kubeconfig"
talosctl --talosconfig "${SCRIPT_DIRECTORY}/talosconfig" kubeconfig "${SCRIPT_DIRECTORY}"
echo "Retrieved kubeconfig"

echo "Wait for the cluster to be healty"
talosctl --talosconfig "${SCRIPT_DIRECTORY}/talosconfig" health
echo "The cluster is now healty"
