*** Settings ***
Library    SSHLibrary

*** Keywords ***
Vaultwarden Alive Endpoint Should Respond
    [Arguments]    ${host}
    ${rc} =    Execute Command    curl -fsS -H "Host: ${host}" http://127.0.0.1/alive
    ...    return_rc=True    return_stdout=False
    Should Be Equal As Integers    ${rc}    0

*** Test Cases ***
Check if vaultwarden is installed correctly
    ${output}  ${rc} =    Execute Command    add-module ${IMAGE_URL} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    json.loads('''${output}''')    modules=json
    Set Suite Variable    ${module_id}    ${output.module_id}

Check if vaultwarden can be configured
    ${rc} =    Execute Command    api-cli run module/${module_id}/configure-module --data '{"host":"vault.example.org","http2https":false,"lets_encrypt":false,"admin_enabled":true}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vaultwarden configuration can be read
    ${output}  ${rc} =    Execute Command    api-cli run module/${module_id}/get-configuration
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{config} =    Evaluate    json.loads('''${output}''')    modules=json
    Should Be Equal As Strings    ${config.host}    vault.example.org
    Should Be Equal    ${config.admin_enabled}    ${True}

Check if vaultwarden works as expected
    Wait Until Keyword Succeeds    45 sec    3 sec
    ...    Vaultwarden Alive Endpoint Should Respond    vault.example.org

Check if vaultwarden uses hardened runtime images
    ${server_img}  ${rc} =    Execute Command    runagent -m ${module_id} sh -c 'printf "%s" "$VAULTWARDEN_SERVER_IMAGE"'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${server_img}    vaultwarden-server
    ${ldap_img}  ${rc} =    Execute Command    runagent -m ${module_id} sh -c 'printf "%s" "$VAULTWARDEN_LDAP_IMAGE"'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${ldap_img}    vaultwarden-ldap
    ${ldd_out}  ${rc} =    Execute Command    runagent -m ${module_id} podman run --rm --entrypoint /bin/sh "${ldap_img}" -c "ldd /usr/local/bin/vaultwarden_ldap"
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${ldd_out}    not found

Check if vaultwarden online SQLite backup and cleanup work
    ${rc} =    Execute Command    runagent -m ${module_id} ../bin/module-dump-state
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec vaultwarden-app sh -c 'ls /data/db_*.sqlite3'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} ../bin/module-cleanup-state
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec vaultwarden-app sh -c 'ls /data/db_*.sqlite3'
    ...    return_rc=True  return_stdout=False
    Should Not Be Equal As Integers    ${rc}  0

Check if vaultwarden is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check in-place upgrade from 1.0.7 to current image
    ${output}  ${rc} =    Execute Command    add-module ghcr.io/bls-isp/vaultwarden:1.0.7 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    json.loads('''${output}''')    modules=json
    ${upgrade_id} =    Set Variable    ${output.module_id}
    ${rc} =    Execute Command    api-cli run module/${upgrade_id}/configure-module --data '{"host":"vault-upgrade.example.org","http2https":false,"lets_encrypt":false,"admin_enabled":true}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    45 sec    3 sec
    ...    Vaultwarden Alive Endpoint Should Respond    vault-upgrade.example.org
    ${rc} =    Execute Command    api-cli run update-module --data '{"module_url":"${IMAGE_URL}","instances":["${upgrade_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    45 sec    3 sec
    ...    Vaultwarden Alive Endpoint Should Respond    vault-upgrade.example.org
    ${legacy_env}  ${rc} =    Execute Command    runagent -m ${upgrade_id} sh -c 'printf "%s" "$SERVER_IMAGE"'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Empty    ${legacy_env}
    ${rc} =    Execute Command    runagent -m ${upgrade_id} ../bin/module-dump-state
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${upgrade_id} ../bin/module-cleanup-state
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    remove-module --no-preserve ${upgrade_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
