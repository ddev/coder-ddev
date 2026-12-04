# Register gopls, which the image installs, as a user-scope MCP server for
# Claude Code, so Claude can find Go references, diagnostics and package APIs
# through it. This runs once per home directory: a marker under
# ~/.local/state records it, so a user who removes the server keeps it removed.
GOPLS_MCP_MARKER="$HOME/.local/state/coder-ddev/gopls-mcp-registered"
if [ ! -e "$GOPLS_MCP_MARKER" ] && command -v claude > /dev/null 2>&1 && command -v gopls > /dev/null 2>&1; then
  # `claude mcp add` fails when the user already has a server named gopls,
  # which counts as registered too.
  claude mcp add --scope user gopls -- gopls mcp > /dev/null 2>&1 || true
  if jq -e '.mcpServers.gopls' "$HOME/.claude.json" > /dev/null 2>&1; then
    mkdir -p "$(dirname "$GOPLS_MCP_MARKER")"
    touch "$GOPLS_MCP_MARKER"
    echo "✓ gopls registered as an MCP server for Claude Code"
  else
    echo "⚠ Could not register gopls as an MCP server for Claude Code"
  fi
fi
