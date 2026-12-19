function ssh-load --description 'Load default SSH keys into the agent (keychain-backed on macOS)'
    set -l loaded (ssh-add -l 2>/dev/null)
    for key in ~/.ssh/id_ed25519 ~/.ssh/id_mldsa44_ed25519 ~/.ssh/id_ecdsa ~/.ssh/id_rsa
        if not test -f $key
            continue
        end
        set -l fp (ssh-keygen -lf $key 2>/dev/null | string split ' ' -f2)
        if string match -q -- "*$fp*" $loaded
            continue
        end
        if test (uname) = Darwin
            ssh-add --apple-use-keychain $key
        else
            ssh-add $key
        end
    end
    ssh-add -l
end
