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
  _admin = "age1pq1kusn74fxfxzljymvge0zm7gmlcqnzew8f7s9kgy79trqqccuf6mt6rrjs0yrngshpq9u8fjv0fsjf7a908ttts8f6cwhlgays2w2q5dn9vwzs3yhez6xyajzstq220gs8cmayrxnx53w2jcfuvmnsfw282q05wv3gv4n45vj4q965kgcks99eys5gqjnj6rcp7remzp5fpmvjzmf8376795htu7p6suu2glu4tu5nyr8xy6a0hdf4rsuyc4zhf5vwaa4va5qqa9j5nf8kg8xqyvhqg393q65heq5qs89q9s62y0dkgqzxv6vc0cz3vstz7fmk9a860q7gar0zxugln0cwqq6za98nyms5fcu8dwzdvmehjh6h30rdnxj7csf4j6f36vjpsjk3drn82lt66puqgcptsante7f3p9qcajtj5gj823rgq4r2zu5vv6qtgg8kcrhd99xcfy3d6u3qre8e2n8qcamwyysfkkp27csjvhmhgcfm2fz6mz6dflmpugn20c9gvd02f9gaenxz9vqcagz3fnq0ymu6gcrhrp82pn42c0798n252c75vsa69x8c7htqm4cwx5hls9w52yfwsgu3rhe2w5rc2z7jqav8d6hxwyer7qrrwaqptumqfgu44m3p2f6fyj6zj44v6dr54wzjg6k5t5hvq0926vfquwrjyyu39d0l3j978evetj9qsxttq4k7et9ycyc70kzeqsw24j4qagk3z24zz6676ukns6v8sjnkjwrhfa79ud2h90rgkwqgud2u2fxjjfaa2vg4988y0jzg7hy6zkdr9qj7sq848ftkq3gys2kq99mk29z4fek87kc4ce0vqfkl9wlaja23kw2uzqq8v8y232uydahkkn5t4rveu8ygh9yj8g3x4c7d52ts04s8cksydfphtzscvjknj58xn9ef2f9nve6w6vsjdpkqap2m83grvd6c58uk0p9jwv6zjnhfh355fgh2zfezwcdfgpa95cm9ypk55g6gmzndzcpzlpq6q35ecunghj6c0upxql4q8qdsjc4wdun9tuc9r32jgzs0sfzr8yn3fnshsc59l3w2tty23wxxmxqj892ae99tqj9kajaqphvyl9729a8f64m04ccjc8kc2jep5d6s7g93smhrfqp48gd8zuzdu34v4qfdt48s0r8zeftkrpl24mxz5mtqz5gql2xyxyv6j5df7sua6snt6lr8nyfz5s2v88c5lxd8twzelvj0jn4kznxlgsze3egvlwty39mtce08d9p4y0a9gmece94adnz0h5affj8s698pzt3equmvhay4xu55e8y7364esmlmkux0v2fv8krjgfv722r2xdt9ajp0v6cvvm8pxzyadl5nxd9nq93dd55f0aa2lxz2amc22zk7terpe4vvxvmsqtkhpnfr5dwy0yjp0jmhfatxh769wjprt9uk06npd5hg54h8nv85spwkscjrajvm9p9y7dn404wn928a4amzfq252564x0z9g6nzmy95s3e3z4e0j7p0y5acagqr4h3akce7r6m08a5ns2uvqx4yzrhehpx8tngrzd5j3ffgcnm63k5uwdws598kpqmnukjw0hjzs3qarp50kav03lqr8edq2sjvcp6vy4rjjuetyw42lpqer7uvjfs53nvn3uuvq2xerpdtxthtd74lpckm56cya76e7jh5d6xsxc8nu3pz2tnrjxhdpnm4vuqzu2kcsp6sl5hevlvrtt0tqpjtrqndxzxt4u4cxfcxrcvwahtuklxy5u97tupk4me52q5w6krqukcawv92eqpp23php84k9jjg2m35tase5qpdn34edj49sm4jzf97dkumnzm0sw9n7n6wx0hkw8md3qzz437wdkwgh8lhp6wesjddc099l6zm38e7muw83nxm2evwjpcgvkhuftl";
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
  "sandbase-api-key.age".publicKeys     = [ _admin ];
  "context7-api-key.age".publicKeys      = [ _admin ];
  "github-mcp-token.age".publicKeys      = [ _admin ];
}
