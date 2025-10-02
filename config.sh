# Cilium configuration The Cilium network library
# is used to provide pod-to-pod communications and
# to replace `kube-proxy` functionalities. Plus,
# Cilium can be used to deploy public services through
# the Kubernetes Gateway API.
CILIUM_VERSION=""

# Kubernetes cluster configuration, indicating how many
# control plane and worker nodes should be initially
# deployed and which OpenStack flavour should be assigned
# to them.
CONTROL_PLANE_NODES=""
CONTROL_PLANE_FLAVOR=""
WORKER_NODES=""
WORKER_FLAVOR=""

# Kubernetes NFS CSI driver configuration. When deploying
# NFS shares on Kubernetes, Manila relies on an external
# NFS provisioner, which must be deployed separately.
NFS_CSI_DRIVER_VERSION=""

# OpenStack application credential file. The easiest
# way to obtain an OpenStack application credential is
# to configure it through the Horizon dashboard, as
# desribed in the README.md. Please be sure to assign
# at least the member and load-balancer_member roles.
OPENRC_FILE_PATH=""

# OpenStack network details. Internal network and
# subnet will be used for communications among the
# nodes of the Kubernetes cluster. The public
# network will be used to publish the control plane
# IP and the `LoadBalancer` Kubernetes services.
INTERNAL_NETWORK_ID=""
INTERNAL_SUBNET_ID=""
PUBLIC_NETWORK_ID=""

# OpenStack Manila shares details. Manila will be
# used to provide NFS shares that support the 
# `ReadWriteMany` access mode.
MANILA_NFS_SHARE_CLIENT=""
MANILA_SHARE_TYPE=""
MANILA_SHARE_NETWORK_ID=""

# OpenStack project details, pointing to the target
# OpenStack tenant where the Kubernetes cluster must
# be created.
OS_PROJECT_ID=""
OS_PROJECT_NAME=""

# Name of the Talos Linux image to use for setting up
# the Kubernetes cluster. If you uploaded this image
# yourself as described in the README.md, this is the
# image name you chose when you executed the 
# `openstack image create` command.
TALOS_IMAGE=""

source "${OPENRC_FILE_PATH}"
