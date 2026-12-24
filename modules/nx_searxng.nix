# modules/nx_searxng.nix
#
# Локальный SearXNG (метапоисковик). Сервис в NixOS называется services.searx,
# но по умолчанию использует пакет pkgs.searxng (актуальный форк).
#
# Доступ: http://127.0.0.1:8888
# Для Firefox: открыть страницу -> добавить как поисковую систему (OpenSearch)
# или задать вручную в настройках поиска (endpoint: /search?q=%s).

{ config, ... }:

{
  services.searx = {
    enable = true;                                             # Включить локальный SearXNG
    environmentFile = config.age.secrets."searxng-env".path;   # Секреты (SEARXNG_SECRET) через agenix

    settings = {
      server = {
        port = 8888;                                           # Локальный порт
        bind_address = "127.0.0.1";                            # Слушать только localhost
        secret_key = "$SEARXNG_SECRET";                        # Берётся из environmentFile (envsubst)
      };
      search = {
        safe_search = 0;                                       # 0=off, 1=moderate, 2=strict
        autocomplete = "duckduckgo";                           # Подсказки поиска
        formats = [ "html" "json" ];                           # JSON нужен для локального API/MCP-интеграций
      };
    };
  };
}
