function __ollama_probe --description "Probe an ollama /v1 endpoint and list its models"
    set -l url $argv[1]
    set -l body (curl -s --max-time 3 $url/models 2>/dev/null)
    if test -n "$body"
        echo "Reachable at $url:"
        echo "$body" | jq -r '.data[].id' 2>/dev/null | sed 's/^/  - /' | sed 's/^  - $/  - (jq missing)/'
    else
        echo "UNREACHABLE: $url"
    end
end

function ollama-host --description "Show or retarget the ollama endpoint used by opencode, pi, and hermes local aliases"
    # Only URLs ending in :11434/v1 are ollama's — the other providers in the
    # same config files (nous portal, lmstudio) are never touched.
    #
    #   ollama-host         — show current endpoints + probe
    #   ollama-host m1max.local — retarget everything at the MacBook's ollama
    #   ollama-host local    — back to this machine's ollama
    #
    # A Mac-side server must listen beyond localhost, or this cannot reach
    # it: OLLAMA_HOST=0.0.0.0 (launchctl setenv OLLAMA_HOST 0.0.0.0, restart
    # the Ollama app) and the firewall must pass port 11434.

    set -l opencode_cfg ~/.config/opencode/opencode.json
    set -l pi_cfg ~/.pi/agent/models.json
    set -l hermes_cfg ~/.hermes/config.yaml

    if test (count $argv) -eq 0
        printf '%-10s %s\n' opencode (cat $opencode_cfg 2>/dev/null | string match -r 'https?://[^" ]*:11434/v1' | head -1)
        printf '%-10s %s\n' pi (cat $pi_cfg 2>/dev/null | string match -r 'https?://[^" ]*:11434/v1' | head -1)
        printf '%-10s %s\n' hermes (cat $hermes_cfg 2>/dev/null | string match -r 'https?://[^" ]*:11434/v1' | head -1)
        echo
        set -l current (cat $opencode_cfg 2>/dev/null | string match -r 'https?://[^" ]*:11434/v1' | head -1)
        __ollama_probe (test -n "$current"; and echo "$current"; or echo http://127.0.0.1:11434/v1)
        return 0
    end

    set -l target $argv[1]
    switch $target
        case local reset
            set target 127.0.0.1:11434
    end
    # Accept a bare hostname, host:port, or http(s) URL; normalize to .../v1.
    if not string match -q 'http*' $target
        set target http://$target
    end
    # http:// contains a colon itself — test the authority (host:port) only.
    set -l authority (string replace -r '^https?://' '' -- $target)
    if not string match -q '*:*' $authority
        set target (string replace -r '^(https?://)([^/]+)' '$1$2:11434' -- $target)
    end
    if not string match -q '*/v1' $target
        set target $target/v1
    end

    # Rewrite in place (cat > follows the ~/.config and ~/.pi symlinks into
    # the repo; ~/.hermes/config.yaml holds the *local alias base_urls).
    for file in $opencode_cfg $pi_cfg $hermes_cfg
        if not test -f $file
            echo "skip (missing): $file" >&2
            continue
        end
        sed -E "s#https?://[^\" ]*:11434/v1#$target#g" $file > $file.tmp
        and cat $file.tmp > $file
        and rm -f $file.tmp
        or begin
            echo "Failed to update $file" >&2
            return 1
        end
        true
    end
    echo "Retargeted opencode, pi, hermes *local aliases -> $target"
    __ollama_probe $target
end
