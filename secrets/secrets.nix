# secrets/secrets.nix
# Карта секретов для agenix + публичный PQ-ключ.
#
# Здесь и карта секретов, и публичный постквантовый ключ admin.
# Ключ admin экспортируется в ~/.zshenv как $PQ_KEY (см. modules/nx_zsh.nix)
# и используется в командах ниже для ручного шифрования.
#
# Приватный PQ-ключ лежит в ~/.config/agenix/keys-pq.txt (локально, НЕ в git).
# Старый до-PQ ключ ~/.config/agenix/keys.txt пока не удалён — на случай отката.
#
# ─────────────────────────────────────────────────────────────────────────
# ⚠️  ragenix пока НЕ умеет работать с PQ-ключами (ошибка "non-identity data"
# при `ragenix -e` / `ragenix -r`). Для ручного редактирования используется
# напрямую `age`. $PQ_KEY доступен в zsh из ~/.zshenv.
# ─────────────────────────────────────────────────────────────────────────
#
# Как добавить новый секрет:
#   1. Добавить строку "имя.age".publicKeys = [ admin ];
#   2. Зашифровать:
#        cd ~/nixos-config/secrets
#        echo -n "СОДЕРЖИМОЕ" | age -e -r "$PQ_KEY" -o имя.age
#   3. Объявить в modules/nx_agenix.nix
#
# Посмотреть / отредактировать существующий секрет:
#   cd ~/nixos-config/secrets
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/f
#   nano /tmp/f
#   age -e -r "$PQ_KEY" -o github-token.age < /tmp/f && shred -u /tmp/f
#
# Конкретные примеры
# Сменить GitHub-токен:
#   age -d -i ~/.config/agenix/keys-pq.txt github-token.age > /tmp/gh
#   # заменить на: access-tokens = github.com=ghp_НОВЫЙ_ТОКЕН
#   age -e -r "$PQ_KEY" -o github-token.age < /tmp/gh && shred -u /tmp/gh
#
# Сменить пароль пользователя:
#   1. Сгенерировать новый хеш:  mkpasswd -m yescrypt
#      (ввести пароль дважды, скопировать $y$j9T$...)
#   2. Обновить секрет:
#        age -d -i ~/.config/agenix/keys-pq.txt lucerno-password.hash.age > /tmp/pw
#        # вставить новый хеш
#        age -e -r "$PQ_KEY" -o lucerno-password.hash.age < /tmp/pw && shred -u /tmp/pw

let
  # Публичный PQ-ключ. Подчёркивание — Nix-конвенция для вспомогательных
  # атрибутов: ragenix/agenix CLI обрабатывают только ключи с суффиксом .age,
  # так что _admin гарантированно пропускается (как и admin, но явнее).
  _admin = "age1pq17tfuydkqqss7grvc76fw6q5lk3g9ntauxdy5c7vsj88t9kkzuvyyxeez9afyk9hlkjz5ksec6v4kjec5pv26zqsvsyl03vjwt25jw9m3k7lhzcvzzyymxtpn53zkugsxjnavysvgu90ldps40tu9age2g8rlwedgdwx0ngr8xfch9gg88fdyeg3q7klk9c4vjfscppxjvytlzdnytfk9sjdzmncxg569vk2h08yxkwqyk2pwsjgmg204v76edr49shysf72vhyxp9e7p8peaereaq4gua5c06apmphf8vme95tnwrjlufyaxjhvevmvmqaefzmf0lgpqs264yzu3pn5m539v5whkrju0efrkt6dzejvczalycuz27zaxm7awq4nsqs63cq9nkfnzffdu7sfzccffytc4d3zc52umk2spmwql4j3hvz4g9gkgz69atgja7sudxdcjx0p2p0yj00sfdyp3eekgpe9cp739ref9cnm5s5ct7jcgqztu6yrpzw0q5n06tqtrwx4eehuv0ecttvkntstsk6q0wfx8ghx2jv5gzva7wda4zgldxfx2wh35sx06jlwqrs3yvwglzc5zh6gq60setq6gqdatrvdhrf9c73633469t5c50wc6m3tddv3s4j6xcr6kxut4kjak7xhdn96m2w4xw3srqnf8rgge82sesqfvna653xl6j9h3kmuxtdny8gz92gnuxz3eccqxznv0m2kwtxfe7q6xphpn3urac6p3q9pveetan9rnvcluyygvcq48wcgk5d9x9ftqje6ezvqgve0vfn9afuz3n7v5a2kcf3y5df2hjdmggwgpwmv3lr76j2n3hy7afxh8asrzzhsvpyngp0lexvm43pfv3a2kr4u2se0hgfc7t28mg3zsger7ptgnll36rnmnhxxuh9xjt4p8d3pjwfr4yhtzh8nrqsfqu9w9m5cv49nf52zl56d677juxa43ql3f7gp2f9le0q4e3wk33ywvf9julylzn2uvwtz6rny5tgmy06c4avr2hxrftfcyvann3nxxx0ee4vjx3rsj03ax7sfa26jajfvv3snphyrzhvl04xdntdv36rzvym0xj6acng7k9z57e4cwmle3qehux4zlpykztwk52gfqh7fneexkrnvg4p54zrx3updyypa9q3l9w4r4hn8yrjmk3wt3cgkrmt033pwljm8lu6dsz2zxv6fek05gpvge0v0haf3fv2sqx8f5046pt6trjt8n4xdhagfcdqy2gfnegxnztxa5p39ay7w9sxrsfheqdu0vcwxahjwf6mzjj7ypum6f34wcxgkf7yjad5afv569dyjr3aqspvq2apcxu4ayumjyv90zyj8f3ggk839aqpuvzje4vg5pggtzwx8uwdfyaqexqkermrw8nlz2xfftaqgkzcf0e3jelenr4q85ft2szchpsvrh9gpuefreh8m0gchxc6dm859prrf52rt28ksxj2993p3l95xpmlqhwqv406ydyl2hk2lctr9655xyhdnut72h5pjeerpela3snazrhm43flqwzla07aj9lddnue7yp6wjxzhnxy9xhgqzw3mq87yfrg2rdkyvvz9vuxj4sxzjz83zwu84zu00rjj6xu7wu5ymapjsm06hc3qr5fhk52t4gfn7r752r6248ukw2hh8a2gu9s6la0azuwuhcprnfwevrtzgxjse9drtx8vk8tf92sfaw985c2fvazvt0e74h0wxpj4s3f65ag3stxv3uftx5h3mt89cy7k2x5gsc639qvxzxhu9r0rs0vk7uzdty03srl7zvx3g50a9m9t96xy6gas37jktfhm8xtkx3sjerfljwtdpnk4x7q9ll8glxn30xpyx9hgelv6v3nplr2ll54dxqueyrzhe0cjn5kfgqcjd6cd9dqr7wyfgdp6r";
in
{
  # Вспомогательный атрибут — для nx_zsh.nix ($PQ_KEY). ragenix его
  # пропускает: обрабатываются только ключи с суффиксом .age.
  inherit _admin;

  "wifi-password.age".publicKeys         = [ _admin ];
  "github-token.age".publicKeys          = [ _admin ];
  "git-credentials.age".publicKeys       = [ _admin ];
  "lucerno-password.hash.age".publicKeys = [ _admin ];
  "rclone-conf.age".publicKeys           = [ _admin ];
  "amneziavpn-conf.age".publicKeys       = [ _admin ];
  "searxng-env.age".publicKeys           = [ _admin ];
  "gpt2giga-env.age".publicKeys          = [ _admin ];
  "sandbase-api-key.age".publicKeys      = [ _admin ];
  "context7-api-key.age".publicKeys      = [ _admin ];
}
