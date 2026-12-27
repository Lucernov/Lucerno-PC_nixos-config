{ lib
, buildGoModule
, fetchFromGitHub
}:

buildGoModule (finalAttrs: {
  pname = "linux-mcp";
  version = "0.3.1";

  src = fetchFromGitHub {
    owner = "Mohabdo21";
    repo = "linux-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-RmtUUl71pwzVCyFwpStb/SnU1fWybvjrM8ujTcnjynQ=";
  };

  vendorHash = "sha256-+t3xRXmo5+Hqyp9s/hW/qyfidb8H7TRRmJH06VIiwDs=";

  ldflags = [ "-s" "-w" ];

  # Тесты зависят от реального окружения Linux (/proc, диски, ping, man, docker).
  # В Nix sandbox они нестабильны/неприменимы.
  doCheck = false;

  meta = {
    description = "Linux system monitoring MCP server";
    homepage = "https://github.com/Mohabdo21/linux-mcp";
    changelog = "https://github.com/Mohabdo21/linux-mcp/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    mainProgram = "linux-mcp";
    platforms = lib.platforms.linux;
  };
})
