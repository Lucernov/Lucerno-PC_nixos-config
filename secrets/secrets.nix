# secrets/secrets.nix
# Карта секретов для agenix.
#
# Здесь перечислены все секреты и публичные age-ключи, которыми их можно
# расшифровать. Приватный ключ лежит в ~/.config/agenix/keys.txt (локально,
# НЕ в git).
#
# Как добавить новый секрет:
#   1. Добавить строку "имя.age".publicKeys = [ admin ];
#   2. Зашифровать: ~/nixos-config/secrets && ragenix -e имя.age -i ~/.config/agenix/keys.txt
#   3. Объявить в modules/nx_agenix.nix
#
# Открыть существующий секрет (посмотреть/изменить)
# cd ~/nixos-config/secrets
# ragenix -e github-token.age -i ~/.config/agenix/keys.txt
#
# Конкретные примеры
# Сменить GitHub-токен:
# cd ~/nixos-config/secrets
# ragenix -e github-token.age -i ~/.config/agenix/keys.txt
# # Заменить содержимое на: access-tokens = github.com=ghp_НОВЫЙ_ТОКЕН
# Сменить git credentials:
# cd ~/nixos-config/secrets
# ragenix -e git-credentials.age -i ~/.config/agenix/keys.txt
# # Заменить на: https://Lucernov:НОВЫЙ_ТОКЕН@github.com
#
# Сменить пароль пользователя:
# # 1. Сгенерировать новый хеш
# mkpasswd -m yescrypt
# # Ввести пароль дважды, скопировать результат
#
# # 2. Обновить секрет
# cd ~/nixos-config/secrets
# ragenix -e lucerno-password.hash.age -i ~/.config/agenix/keys.txt
# # Вставить новый хеш $y$j9T$...
#
# Обновить rclone.conf (например, после rclone config reconnect):
# # 1. Посмотреть текущий конфиг
# cat ~/.config/rclone/rclone.conf
#
# # 2. Обновить секрет
# cd ~/nixos-config/secrets
# ragenix -e rclone-conf.age -i ~/.config/agenix/keys.txt
# # Вставить новый конфиг целиком
#
# Обновить AmneziaVPN.conf:
# cd ~/nixos-config/secrets
# ragenix -e amneziavpn-conf.age -i ~/.config/agenix/keys.txt
# # Вставить новый конфиг целиком

let
  # Публичный age-ключ пользователя lucerno
  admin = "age1pq1kusn74fxfxzljymvge0zm7gmlcqnzew8f7s9kgy79trqqccuf6mt6rrjs0yrngshpq9u8fjv0fsjf7a908ttts8f6cwhlgays2w2q5dn9vwzs3yhez6xyajzstq220gs8cmayrxnx53w2jcfuvmnsfw282q05wv3gv4n45vj4q965kgcks99eys5gqjnj6rcp7remzp5fpmvjzmf8376795htu7p6suu2glu4tu5nyr8xy6a0hdf4rsuyc4zhf5vwaa4va5qqa9j5nf8kg8xqyvhqg393q65heq5qs89q9s62y0dkgqzxv6vc0cz3vstz7fmk9a860q7gar0zxugln0cwqq6za98nyms5fcu8dwzdvmehjh6h30rdnxj7csf4j6f36vjpsjk3drn82lt66puqgcptsante7f3p9qcajtj5gj823rgq4r2zu5vv6qtgg8kcrhd99xcfy3d6u3qre8e2n8qcamwyysfkkp27csjvhmhgcfm2fz6mz6dflmpugn20c9gvd02f9gaenxz9vqcagz3fnq0ymu6gcrhrp82pn42c0798n252c75vsa69x8c7htqm4cwx5hls9w52yfwsgu3rhe2w5rc2z7jqav8d6hxwyer7qrrwaqptumqfgu44m3p2f6fyj6zj44v6dr54wzjg6k5t5hvq0926vfquwrjyyu39d0l3j978evetj9qsxttq4k7et9ycyc70kzeqsw24j4qagk3z24zz6676ukns6v8sjnkjwrhfa79ud2h90rgkwqgud2u2fxjjfaa2vg4988y0jzg7hy6zkdr9qj7sq848ftkq3gys2kq99mk29z4fek87kc4ce0vqfkl9wlaja23kw2uzqq8v8y232uydahkkn5t4rveu8ygh9yj8g3x4c7d52ts04s8cksydfphtzscvjknj58xn9ef2f9nve6w6vsjdpkqap2m83grvd6c58uk0p9jwv6zjnhfh355fgh2zfezwcdfgpa95cm9ypk55g6gmzndzcpzlpq6q35ecunghj6c0upxql4q8qdsjc4wdun9tuc9r32jgzs0sfzr8yn3fnshsc59l3w2tty23wxxmxqj892ae99tqj9kajaqphvyl9729a8f64m04ccjc8kc2jep5d6s7g93smhrfqp48gd8zuzdu34v4qfdt48s0r8zeftkrpl24mxz5mtqz5gql2xyxyv6j5df7sua6snt6lr8nyfz5s2v88c5lxd8twzelvj0jn4kznxlgsze3egvlwty39mtce08d9p4y0a9gmece94adnz0h5affj8s698pzt3equmvhay4xu55e8y7364esmlmkux0v2fv8krjgfv722r2xdt9ajp0v6cvvm8pxzyadl5nxd9nq93dd55f0aa2lxz2amc22zk7terpe4vvxvmsqtkhpnfr5dwy0yjp0jmhfatxh769wjprt9uk06npd5hg54h8nv85spwkscjrajvm9p9y7dn404wn928a4amzfq252564x0z9g6nzmy95s3e3z4e0j7p0y5acagqr4h3akce7r6m08a5ns2uvqx4yzrhehpx8tngrzd5j3ffgcnm63k5uwdws598kpqmnukjw0hjzs3qarp50kav03lqr8edq2sjvcp6vy4rjjuetyw42lpqer7uvjfs53nvn3uuvq2xerpdtxthtd74lpckm56cya76e7jh5d6xsxc8nu3pz2tnrjxhdpnm4vuqzu2kcsp6sl5hevlvrtt0tqpjtrqndxzxt4u4cxfcxrcvwahtuklxy5u97tupk4me52q5w6krqukcawv92eqpp23php84k9jjg2m35tase5qpdn34edj49sm4jzf97dkumnzm0sw9n7n6wx0hkw8md3qzz437wdkwgh8lhp6wesjddc099l6zm38e7muw83nxm2evwjpcgvkhuftl";
in
{
  "wifi-password.age".publicKeys         = [ admin ];
  "github-token.age".publicKeys          = [ admin ];
  "git-credentials.age".publicKeys       = [ admin ];
  "lucerno-password.hash.age".publicKeys = [ admin ];
  "rclone-conf.age".publicKeys           = [ admin ];
  "amneziavpn-conf.age".publicKeys       = [ admin ];
}
