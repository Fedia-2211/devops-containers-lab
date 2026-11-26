# DevOps Containers Lab - one Ubuntu VM with Docker and Kubernetes tools.
#   devbox  192.168.56.30   6 GB RAM, 4 CPUs
#   Your laptop -> http://localhost:8090   (VM port 80:  docker compose web)
#   Your laptop -> http://localhost:8091   (VM port 8080: Kubernetes ingress, later)
#
# Tip: stop the incident-lab VMs first (vagrant halt in that folder) to free RAM.

Vagrant.configure("2") do |config|
  config.vm.box = "ubuntu/jammy64"
  config.vm.box_check_update = false

  config.vm.define "devbox" do |dev|
    dev.vm.hostname = "devbox"
    dev.vm.network "private_network", ip: "192.168.56.30"
    # Fixed SSH port so it never collides with your other Vagrant labs.
    dev.vm.network "forwarded_port", guest: 22,   host: 2243, id: "ssh"
    dev.vm.network "forwarded_port", guest: 80,   host: 8090
    dev.vm.network "forwarded_port", guest: 8080, host: 8091

    dev.vm.provider "virtualbox" do |vb|
      vb.name   = "containers-devbox"
      vb.memory = 6144
      vb.cpus   = 4
    end

    dev.vm.provision "shell", path: "provision/devbox.sh"
  end
end
