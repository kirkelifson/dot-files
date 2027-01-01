# Autoload for SSH commands and existing tmux shells as well as new terminals.
if command -sq hermes; and command -sq hermes-sway
    function hermes --description 'Run Hermes with the configured Sway desktop'
        command hermes-sway $argv
    end
end
