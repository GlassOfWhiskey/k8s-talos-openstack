#!/bin/bash

SCRIPT_DIRECTORY="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

source "${SCRIPT_DIRECTORY}/config.sh"

KUBERNETES_VERSION=$(kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" version | grep 'Server' | awk '{print $NF}')
KUBERNETES_MAJOR_MINOR=${KUBERNETES_VERSION%.*}

CLOUD_PROVIDER_OPENSTACK_BASE_URL="https://raw.githubusercontent.com/kubernetes/cloud-provider-openstack/refs/heads/release-${KUBERNETES_MAJOR_MINOR:1}/manifests"
NFS_CSI_DRIVER_BASE_URL="https://raw.githubusercontent.com/kubernetes-csi/csi-driver-nfs/refs/heads/master/deploy/${NFS_CSI_DRIVER_VERSION}"

echo "Creating cloud-config secret"
cat <<EOF >> "${SCRIPT_DIRECTORY}/cloud-config"
[Global]
auth-url=${OS_AUTH_URL}
application-credential-id=${OS_APPLICATION_CREDENTIAL_ID}
application-credential-secret=${OS_APPLICATION_CREDENTIAL_SECRET}
region=${OS_REGION_NAME}

[LoadBalancer]
subnet-id=${INTERNAL_SUBNET_ID}
floating-network-id=${PUBLIC_NETWORK_ID}
EOF

kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" create secret generic  \
    --from-file=cloud.conf="${SCRIPT_DIRECTORY}/cloud-config"                                                                               \
    cloud-config
rm -f "${SCRIPT_DIRECTORY}/cloud-config"
echo "Created cloud-config secret"

echo "Deploying OpenStack cloud controller manager"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/controller-manager/cloud-controller-manager-role-bindings.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/controller-manager/cloud-controller-manager-roles.yaml"
curl -fsSL "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/controller-manager/openstack-cloud-controller-manager-ds.yaml" |
    sed -e "s;value: kubernetes;value: ${OS_PROJECT_NAME};g"                                                    |
    kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f -
echo "Deployed OpenStack cloud controller manager"

echo "Deploying Cinder CSI plugin"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/cinder-csi-plugin/cinder-csi-controllerplugin-rbac.yaml"
curl -fsSL "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/cinder-csi-plugin/cinder-csi-controllerplugin.yaml" |
    sed -e "s;value: kubernetes;value: ${OS_PROJECT_NAME};g"                                         |
    kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f -
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/cinder-csi-plugin/cinder-csi-nodeplugin-rbac.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/cinder-csi-plugin/cinder-csi-nodeplugin.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/cinder-csi-plugin/cinder-csi-driver.yaml"
echo "Deployed Cinder CSI plugin"

echo "Creating Cinder StorageClass objects"
for name in 'Fast' 'Work' 'Cold'; do
cat <<EOF | kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" create -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: csi-cinder-$(echo "${name}" | tr '[:upper:]' '[:lower:]')
provisioner: cinder.csi.openstack.org
parameters:
  type: '${name} Storage'
EOF
done
echo "Created Cinder StorageClass objects"

echo "Deploying NFS CSI driver"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${NFS_CSI_DRIVER_BASE_URL}/csi-nfs-controller.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${NFS_CSI_DRIVER_BASE_URL}/csi-nfs-driverinfo.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${NFS_CSI_DRIVER_BASE_URL}/csi-nfs-node.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" apply -f \
    "${NFS_CSI_DRIVER_BASE_URL}/rbac-csi-nfs.yaml"
echo "Deployed NFS CSI driver"

echo "Deploying Manila CSI plugin"
curl -fsSL "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/manila-csi-plugin/csi-controllerplugin-rbac.yaml"  |
    sed -e "s;namespace: default;namespace: kube-system;g" -e "s;SHARE-PROTOCOL;NFS;g"                           |
    kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" apply -f -
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/manila-csi-plugin/csi-nodeplugin-rbac.yaml"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" apply -f \
    "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/manila-csi-plugin/csidriver.yaml"
curl -fsSL "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/manila-csi-plugin/csi-nodeplugin.yaml" |
    sed -e "s;FWD-NODEPLUGIN;csi-nfsplugin;g" -e "s;SHARE-PROTOCOL;NFS;g"               |
    kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" apply -f -

mkdir "${SCRIPT_DIRECTORY}/manila-csi-plugin" 
curl -fsSL "${CLOUD_PROVIDER_OPENSTACK_BASE_URL}/manila-csi-plugin/csi-controllerplugin.yaml" \
    -o "${SCRIPT_DIRECTORY}/manila-csi-plugin/csi-controllerplugin.yaml"
sed -i -e "s;FWD-NODEPLUGIN;csi-nfsplugin;g" -e "s;SHARE-PROTOCOL;NFS;g" "${SCRIPT_DIRECTORY}/manila-csi-plugin/csi-controllerplugin.yaml"

# Increase Manila default timeout
cat <<EOF >> "${SCRIPT_DIRECTORY}/manila-csi-plugin/add-timeout.yaml"
- op: add
  path: /spec/template/spec/containers/0/args/-
  value: "--timeout=3m"
- op: add
  path: /spec/template/spec/containers/1/args/-
  value: "--timeout=3m"
EOF

cat <<EOF >> "${SCRIPT_DIRECTORY}/manila-csi-plugin/kustomization.yaml"
resources:
  - csi-controllerplugin.yaml
patches:
  - path: add-timeout.yaml
    target:
      group: apps
      version: v1
      kind: StatefulSet
      name: openstack-manila-csi-controllerplugin
EOF

kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" kustomize    \
    -o "${SCRIPT_DIRECTORY}/manila-csi-plugin/csi-controllerplugin.yaml"                                \
    "${SCRIPT_DIRECTORY}/manila-csi-plugin"
kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" --namespace "kube-system" apply -f \
    "${SCRIPT_DIRECTORY}/manila-csi-plugin/csi-controllerplugin.yaml"
rm -rf "${SCRIPT_DIRECTORY}/manila-csi-plugin"
echo "Deployed Manila CSI plugin"

echo "Creating Manila Secret object"
cat <<EOF | kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" create -f -
apiVersion: v1
kind: Secret
metadata:
  name: csi-manila-secrets
  namespace: kube-system
stringData:
  os-authURL: ${OS_AUTH_URL}
  os-applicationCredentialID: ${OS_APPLICATION_CREDENTIAL_ID}
  os-applicationCredentialSecret: ${OS_APPLICATION_CREDENTIAL_SECRET}
  os-region: ${OS_REGION_NAME}
EOF
echo "Created Manila Secret object"

echo "Creating Manila StorageClass objects"
cat <<EOF | kubectl --kubeconfig "${SCRIPT_DIRECTORY}/kubeconfig" --context "admin@${OS_PROJECT_NAME}" create -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: csi-manila-nfs
provisioner: manila.csi.openstack.org
parameters:
  type: ${MANILA_SHARE_TYPE}
  shareNetworkID: ${MANILA_SHARE_NETWORK_ID}
  nfs-shareClient: ${MANILA_NFS_SHARE_CLIENT}
  csi.storage.k8s.io/provisioner-secret-name: csi-manila-secrets
  csi.storage.k8s.io/provisioner-secret-namespace: kube-system
  csi.storage.k8s.io/node-stage-secret-name: csi-manila-secrets
  csi.storage.k8s.io/node-stage-secret-namespace: kube-system
  csi.storage.k8s.io/node-publish-secret-name: csi-manila-secrets
  csi.storage.k8s.io/node-publish-secret-namespace: kube-system
EOF
echo "Created Manila StorageClass objects"
