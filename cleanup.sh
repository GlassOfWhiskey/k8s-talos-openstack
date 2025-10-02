#!/bin/bash

SCRIPT_DIRECTORY="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

source "${SCRIPT_DIRECTORY}/config.sh"

read -p "Are you sure you want to clean Kubernetes resources [Y/n]? " -n 1 -r
if [[ $REPLY =~ ^[Yy]$ ]]; then

    for i in $(seq 1 ${WORKER_NODES}); do
        echo "Deleting talos-worker-${i} server"
        openstack server delete talos-worker-${i}
        echo "Deleted talos-worker-${i} server"
    done

    for i in $(seq 1 ${CONTROL_PLANE_NODES}); do
        echo "Deleting talos-control-plane-${i} server"
        openstack server delete talos-control-plane-${i}
        echo "Deleted talos-control-plane-${i} server"

        echo "Deleting talos-control-plane-${i} port"
        openstack port delete talos-control-plane-${i}
        echo "Deleted talos-control-plane-${i} port"
    done

    echo "Deleting talos-control-plane loadbalancer"
    openstack loadbalancer delete --cascade --wait talos-control-plane
    echo "Deleted talos-control-plane loadbalancer"

    echo "Deleting security groups"
    openstack security group delete internal
    openstack security group delete kubernetes
    openstack security group delete talosctl
    echo "Deleted security groups"

    echo "Deleting dangling floating IPs"
    openstack floating ip list --project "${OS_PROJECT_ID}" --status DOWN -f json | jq -r '.[] | .ID' | \
        while read i; do openstack floating ip delete $i; done
    echo "Deleted dangling floating IPs"

    echo "Removing local files"
    rm -f "${SCRIPT_DIRECTORY}/controlplane.yaml"
    rm -f "${SCRIPT_DIRECTORY}/kubeconfig"
    rm -f "${SCRIPT_DIRECTORY}/talosconfig"
    rm -f "${SCRIPT_DIRECTORY}/worker.yaml"
    echo "Removed local files"
fi
