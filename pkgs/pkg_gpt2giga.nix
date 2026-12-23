# pkgs/pkg_gpt2giga.nix
#
# gpt2giga — OpenAI/Anthropic/Gemini-compatible proxy для GigaChat API.
# Апстрим: https://github.com/ai-forever/gpt2giga
#
# Упаковано как Python-приложение (CLI: gpt2giga).
# Секреты/настройки не хранятся в пакете: передаются через --env-path
# (в системе путь берётся из agenix: config.age.secrets."gpt2giga-env".path).

{ lib
, python3
, fetchFromGitHub
, fetchPypi
}:

let
  # В nixpkgs python3.pkgs.gigachat отсутствует (на момент упаковки),
  # поэтому зависимость собирается локально.
  gigachat = python3.pkgs.buildPythonPackage rec {
    pname = "gigachat";
    version = "0.2.4";
    pyproject = true;

    src = fetchPypi {
      inherit pname version;
      hash = "sha256-pFyNVCw1PdSmH87soe4ML/ECGdiRM1t3aonT3k+CH60=";
    };

    build-system = with python3.pkgs; [
      hatchling
    ];

    dependencies = with python3.pkgs; [
      httpx
      pydantic
      pydantic-settings
    ];

    pythonImportsCheck = [ "gigachat" ];

    meta = with lib; {
      description = "Python library for GigaChat API";
      homepage = "https://github.com/ai-forever/gigachat";
      license = licenses.mit;
      platforms = platforms.linux;
    };
  };
in
python3.pkgs.buildPythonApplication {
  pname = "gpt2giga";
  version = "0.3.2";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "ai-forever";
    repo = "gpt2giga";
    rev = "v0.3.2";
    hash = "sha256-hrY/Swou8M9ids6PM1qv0wTfd8dgbkWPvjk+CA/wyHo=";
  };

  build-system = with python3.pkgs; [
    hatchling
  ];

  # В nixpkgs версии зависимостей могут отличаться от pyproject upstream.
  # Ослабляем ограничения, чтобы использовать версии из nixpkgs.
  pythonRelaxDeps = true;

  dependencies = with python3.pkgs; [
    aiohttp
    aioitertools
    anthropic
    certifi
    fastapi
    gigachat
    google-genai
    httpx
    loguru
    openai
    pillow
    pydantic-settings
    python-dotenv
    pyyaml
    sse-starlette
    starlette
    tiktoken
    uvicorn
  ];

  # Тесты upstream требуют сетевых/интеграционных условий и dev-зависимостей.
  doCheck = false;

  pythonImportsCheck = [ "gpt2giga" ];

  meta = with lib; {
    description = "Proxy that exposes GigaChat via OpenAI/Anthropic/Gemini-compatible APIs";
    homepage = "https://github.com/ai-forever/gpt2giga";
    license = licenses.mit;
    mainProgram = "gpt2giga";
    platforms = platforms.linux;
  };
}
