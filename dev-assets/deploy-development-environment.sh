#!/usr/bin/env bash
# Deploy a environment suitable for development.
#
# Copyright 2025 林博仁(Buo-ren Lin) <buo.ren.lin@gmail.com>
# SPDX-License-Identifier: CC-BY-SA-4.0+ OR LicenseRef-Apache-2.0-If-Not-Used-In-Template-Projects

printf \
    'Info: Configuring the defensive interpreter behaviors...\n'
set_opts=(
    # Terminate script execution when an unhandled error occurs
    -o errexit
    -o errtrace

    # Terminate script execution when an unset parameter variable is
    # referenced
    -o nounset
)
if ! set "${set_opts[@]}"; then
    printf \
        'Error: Unable to configure the defensive interpreter behaviors.\n' \
        1>&2
    exit 1
fi

printf \
    'Info: Checking the existence of the required commands...\n'
required_commands=(
    realpath
    stat
)
flag_required_command_check_failed=false
for command in "${required_commands[@]}"; do
    if ! command -v "${command}" >/dev/null; then
        flag_required_command_check_failed=true
        printf \
            'Error: This program requires the "%s" command to be available in your command search PATHs.\n' \
            "${command}" \
            1>&2
    fi
done
if test "${flag_required_command_check_failed}" == true; then
    printf \
        'Error: Required command check failed, please check your installation.\n' \
        1>&2
    exit 1
fi

printf \
    'Info: Configuring the convenience variables...\n'
if test -v BASH_SOURCE; then
    # Convenience variables may not need to be referenced
    # shellcheck disable=SC2034
    {
        printf \
            'Info: Determining the absolute path of the program...\n'
        if ! script="$(
            realpath \
                --strip \
                "${BASH_SOURCE[0]}"
            )"; then
            printf \
                'Error: Unable to determine the absolute path of the program.\n' \
                1>&2
            exit 1
        fi
        script_dir="${script%/*}"
        script_filename="${script##*/}"
        script_name="${script_filename%%.*}"
    }
fi
# Convenience variables may not need to be referenced
# shellcheck disable=SC2034
{
    script_basecommand="${0}"
    script_args=("${@}")
}

printf \
    'Info: Setting the ERR trap...\n'
trap_err(){
    printf \
        'Error: The program prematurely terminated due to an unhandled error.\n' \
        1>&2
    exit 99
}
if ! trap trap_err ERR; then
    printf \
        'Error: Unable to set the ERR trap.\n' \
        1>&2
    exit 1
fi

project_dir="${script_dir%/*}"

printf \
    'Info: Loading common function definitions...\n'
functions_file="${script_dir}/functions.sh"
# shellcheck source=SCRIPTDIR/functions.sh
if ! source "${functions_file}"; then
    printf \
        'Error: Unable to load the common function definitions file.\n' \
        1>&2
    exit 1
fi

if ! distro_id=$(get_distro_identifier); then
    printf \
        'Error: Unable to query the operating system distribution identifier.\n' \
        1>&2
    exit 1
fi

if ! distro_categories=$(get_distro_categories); then
    printf \
        'Error: Unable to query the operating system distribution categories.\n' \
        1>&2
    exit 1
fi

printf \
    'Info: Checking the existence of the OS distro-specific required commands...\n'
if ! check_distro_specific_required_commands \
    "${distro_id}" \
    "${distro_categories}"; then
    printf \
        'Error: Required command check failed for the current distribution.\n' \
        1>&2
    exit 1
fi

if ! check_running_user; then
    exit 1
fi

if ! refresh_package_manager_local_cache \
    "${distro_id}" \
    "${distro_categories}"; then
    printf \
        'Error: Unable to refresh the local package manager cache for the current distribution.\n' \
        1>&2
    exit 1
fi

if test "${distro_id}" == 'ubuntu'; then
    if ! check_distro_packages_installed curl; then
        if ! install_distro_packages curl; then
            printf \
                'Error: Unable to install the required packages for the switch_ubuntu_local_mirror function.\n' \
                1>&2
            exit 2
        fi
    fi

    if ! switch_ubuntu_local_mirror; then
        printf \
            'Error: Unable to switch Ubuntu software sources to local mirror.\n' \
            1>&2
        exit 1
    fi
fi

script_dependencies_pkgs=(
    # For detecting the type of the development environment
    grep
    virt-what

    # For the usermod command
    passwd
)
if ! check_distro_packages_installed \
    "${script_dependencies_pkgs[@]}"; then
    print_progress 'Installing the required packages for the script dependencies...'
    if ! install_distro_packages "${script_dependencies_pkgs[@]}"; then
        printf \
            'Error: Unable to install the required packages for the script dependencies.\n' \
            1>&2
        exit 2
    fi
fi

print_progress 'Checking the type of the development environment...'
if ! virt_types_raw="$(virt-what)"; then
    printf \
        'Error: Unable to determine the type of the development environment.\n' \
        1>&2
    exit 2
fi
if ! mapfile -t virt_types <<<"${virt_types_raw}"; then
    printf \
        'Error: Unable to load the virt-what output into an array.\n' \
        1>&2
    exit 2
fi
if test "${#virt_types[@]}" -eq 1; then
    printf \
        'Info: Detected virtualization types:\n\n'
    for type in "${virt_types[@]}"; do
        printf '* %s\n' "${type}"
    done
    printf '\n'
else
    printf \
        'Info: No virtualization detected.\n'
fi

grep_opts=(
    --word-regexp
    --quiet
)
if echo "${virt_types[*]}" | grep "${grep_opts[@]}" docker; then
    if ubuntu_passwd="$(getent passwd ubuntu)"; then
        print_progress 'Configuring the librenms user...'
        printf \
            'Info: Changing the home directory of the "ubuntu" user to /opt/librenms...\n'
        if ! ubuntu_homedir="$(cut -d: -f6 <<<"${ubuntu_passwd}")"; then
            printf \
                'Error: Unable to determine the home directory of the "ubuntu" user.\n' \
                1>&2
            exit 2
        fi

        if test "${ubuntu_homedir}" != /opt/librenms; then
            printf \
                'Info: Changing the home directory of the "ubuntu" user to /opt/librenms...\n'
            usermod_opts=(
                --home /opt/librenms
            )
            if ! usermod "${usermod_opts[@]}" ubuntu; then
                printf \
                    'Error: Unable to change the home directory of the "ubuntu" user.\n' \
                    1>&2
                exit 2
            fi
        fi

        printf \
            'Info: Changing the login name of "ubuntu" user to "librenms"...\n'
        usermod_opts=(
            --login librenms
        )
        if ! usermod "${usermod_opts[@]}" ubuntu; then
            printf \
                'Error: Unable to change the login name of the "ubuntu" user.\n' \
                1>&2
            exit 2
        fi

        printf \
            'Info: Changing the "ubuntu" primary group name to "librenms"...\n'
        groupmod_opts=(
            --new-name librenms
        )
        if ! groupmod "${groupmod_opts[@]}" ubuntu; then
            printf \
                'Error: Unable to change the primary group name of the "ubuntu" user.\n' \
                1>&2
            exit 2
        fi
    fi
fi

# Install Required Packages - Installing LibreNMS - LibreNMS Docs
# https://docs.librenms.org/Installation/Install-LibreNMS/#install-required-packages
build_dependencies_pkgs=(
    acl
    curl
    fping
    git
    graphviz
    imagemagick
    mariadb-client
    mariadb-server
    mtr-tiny
    nginx-full
    nmap
    php
    php-cli
    php-curl
    php-fpm
    php-gd
    php-gmp
    php-json
    php-mbstring
    php-mysql
    php-snmp
    php-xml
    php-zip
    python3-command-runner
    python3-dotenv
    python3-pip
    python3-psutil
    python3-pymysql
    python3-redis
    python3-setuptools
    python3-systemd
    rrdtool
    snmp
    snmpd
    traceroute
    unzip
    whois
)
if ! check_distro_packages_installed \
    "${build_dependencies_pkgs[@]}"; then
    print_progress 'Installing the required packages for the build dependencies...'
    if ! install_distro_packages "${build_dependencies_pkgs[@]}"; then
        printf \
            'Error: Unable to install the required packages for the build dependencies.\n' \
            1>&2
        exit 2
    fi
fi

auxillary_pkgs=(
    less
    tmux
    vim
)
if ! check_distro_packages_installed \
    "${auxillary_pkgs[@]}"; then
    print_progress 'Installing the auxillary packages for development...'
    if ! install_distro_packages "${auxillary_pkgs[@]}"; then
        printf \
            'Error: Unable to install the auxillary packages for development.\n' \
            1>&2
        exit 2
    fi
fi

if ! workaround_git_dubious_ownership_error "${project_dir}"; then
    printf \
        "Error: Unable to workaround Git's \"detected dubious ownership...\" error.\\n" \
        1>&2
    exit 1
fi

printf \
    'Info: Operation completed without errors, run the "su - librenms" command to enter the proper user for development.\n'
