#!/bin/bash

SCRIPT_DIRECTORY="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

source "${SCRIPT_DIRECTORY}/config.sh"

GATEWAY_API_CRD_BASE_URL="https://raw.githubusercontent.com/kubernetes-sigs/gateway-api/v1.2.0/config/crd"

echo "Installing the Gateway API CRDs"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/standard/gateway.networking.k8s.io_gatewayclasses.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/standard/gateway.networking.k8s.io_gateways.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/standard/gateway.networking.k8s.io_httproutes.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/standard/gateway.networking.k8s.io_referencegrants.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/standard/gateway.networking.k8s.io_grpcroutes.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${GATEWAY_API_CRD_BASE_URL}/experimental/gateway.networking.k8s.io_tlsroutes.yaml"
echo "Installed the Gateway API CRDs"

echo "Installing the latest Cilium CLI"
CILIUM_CLI_VERSION=$(curl -s https://raw.githubusercontent.com/cilium/cilium-cli/main/stable.txt)
GOOS=$(go env GOOS)
GOARCH=$(go env GOARCH)
curl -L --remote-name-all https://github.com/cilium/cilium-cli/releases/download/${CILIUM_CLI_VERSION}/cilium-${GOOS}-${GOARCH}.tar.gz{,.sha256sum}
sha256sum --check cilium-${GOOS}-${GOARCH}.tar.gz.sha256sum
tar -C "${SCRIPT_DIRECTORY}" -xzvf cilium-${GOOS}-${GOARCH}.tar.gz
rm cilium-${GOOS}-${GOARCH}.tar.gz{,.sha256sum}
echo "Installed Cilium CLI version $("${SCRIPT_DIRECTORY}/cilium" version | grep 'stable' | awk '{print $NF}')"

echo "Install Cilium CNI with support for Gateway API"
"${SCRIPT_DIRECTORY}/cilium" install                                                                                                                    \
    --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig"                                                                                                       \
    --context "admin@${OS_PROJECT_NAME}"                                                                                                                \
    --version "${CILIUM_VERSION}"                                                                                                                       \
    --set ipam.mode=kubernetes                                                                                                                          \
    --set kubeProxyReplacement=true                                                                                                                     \
    --set securityContext.capabilities.ciliumAgent="{CHOWN,KILL,NET_ADMIN,NET_RAW,IPC_LOCK,SYS_ADMIN,SYS_RESOURCE,DAC_OVERRIDE,FOWNER,SETGID,SETUID}"   \
    --set securityContext.capabilities.cleanCiliumState="{NET_ADMIN,SYS_ADMIN,SYS_RESOURCE}"                                                            \
    --set cgroup.autoMount.enabled=false                                                                                                                \
    --set cgroup.hostRoot=/sys/fs/cgroup                                                                                                                \
    --set k8sServiceHost=localhost                                                                                                                      \
    --set k8sServicePort=7445                                                                                                                           \
    --set gatewayAPI.enabled=true                                                                                                                       \
    --set gatewayAPI.enableAlpn=true                                                                                                                    \
    --set gatewayAPI.enableAppProtocol=true
echo "Installed Cilium CNI version $("${SCRIPT_DIRECTORY}/cilium" version --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" | grep 'running' | awk '{print $NF}')"

rm -f "${SCRIPT_DIRECTORY}/cilium"
