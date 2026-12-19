# Контрольная работа № 2: Nextcloud (vvot22)

**Курс:** облачные технологии. **Задача:** инфраструктура через Terraform + полная установка Nextcloud 30 через Ansible с Apache 2.4, PHP 8.3, PostgreSQL 16.

## Зафиксированная версия и архитектура

- **Nextcloud 30.0.17**, официальный архив `https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2` с проверкой SHA256.
- Ubuntu 24.04 LTS; Yandex Cloud Compute Cloud (standard-v3, 4 vCPU, 8 GiB, preemptible, network-ssd 20 GiB, public IPv4).
- Одна VPC-сеть, одна подсеть `/24`, одна security group (TCP 22/80 вход; любой IPv4 исход), одна VM.
- Существующая **публичная** DNS-зона `vvot22-zone` (`vvot22.itiscl.ru.`): Terraform создаёт **только** `A files.vvot22.itiscl.ru.` со значением публичного IP и TTL 600. DNS-зона не управляется Terraform и не удаляется.
- Web: Apache 2.4 `http://files.vvot22.itiscl.ru/` и `http://<public-ip>/` (без HTTPS).
- PostgreSQL 16: пользователь и база `nextcloud` создаются через `community.postgresql`.
- Nextcloud устанавливается **из командной строки** через `occ maintenance:install`, администратор `admin`, каталог `/var/www/nextcloud-data`.
- Terraform: один root module в `terraform/`, один `terraform.tfstate`; `terraform apply` выполняется однократно для всех ресурсов.

> Учебное окружение с HTTP (без TLS) и неподдерживаемой в 2026 году веткой Nextcloud 30 **не предназначено для реальных личных данных**. После записи скринкаста удалите VM, сеть и A-запись через `terraform destroy`. Старую DNS-зону не удалять.

## Структура репозитория

```text
.
├── terraform/
│   ├── versions.tf
│   ├── main.tf
│   └── outputs.tf
├── ansible/
│   ├── requirements.yml
│   ├── site.yml
│   └── templates/
│       ├── nextcloud.conf.j2
│       └── nextcloud-php.ini.j2
├── scripts/
│   └── generate_inventory.sh
├── .gitignore
└── README.md
```

## 0. Требования на Mac (контроллере)

Установлены `yc`, `terraform`, `ansible` (Ansible запускается на Mac; Ubuntu — только целевой хост). Проверьте:

```bash
yc --version
terraform version
ansible --version
ssh-keygen -lf ~/.ssh/id_ed25519.pub
```

Если Terraform или Ansible не установлены на Mac, можно установить их через Homebrew: `brew install hashicorp/tap/terraform ansible`. Если публичного SSH-ключа ещё нет: `ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519` (не заменяйте существующий!). Если у вас другой ключ, поменяйте `local.pub_key` в `terraform/main.tf` и `KEY_PATH` в `scripts/generate_inventory.sh`.

Проверить существующую DNS-зону и занятые CIDR:

```bash
yc dns zone list --folder-id b1gpe7bdr7lts5g4ktpv
yc vpc subnet list --folder-id b1gpe7bdr7lts5g4ktpv
```

В `terraform/main.tf` начальный CIDR равен `10.77.22.0/24`; если уже занят/пересекается с сетями в каталоге, выберите другой частный `/24` **до** `terraform apply`. Начальная зона доступности `ru-central1-d`; если Yandex Cloud возвращает ошибку ресурсов/квот, можно заменить `local.zone` на доступную зону.

## 1. Аутентификация и Terraform

IAM-токен получаем на Mac непосредственно перед запуском. Он живёт не больше 12 часов и никуда не записывается в репозиторий:

```bash
export YC_TOKEN="$(yc iam create-token)"
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply
terraform output -raw vm_public_ip
cd ..
```

`terraform apply` должен создать сеть, подсеть, security group, VM и DNS A-запись **за один apply**. После успешного запуска проверьте идемпотентность:

```bash
terraform -chdir=terraform apply
# Expected: No changes.
```

Если токен истёк, обновите `export YC_TOKEN="$(yc iam create-token)"` и повторите команду. Если отсутствует разрешение на 4 vCPU/8 GiB, проверьте Compute Cloud квоту — менять размеры нельзя по условиям работы.

## 2. Ansible и пароли (только environment variables)

Установите требуемые Ansible collections на Mac:

```bash
ansible-galaxy collection install -r ansible/requirements.yml
./scripts/generate_inventory.sh
ansible -i ansible/inventory.ini nextcloud -m ansible.builtin.ping
```

**Важно:** для идемпотентности используйте **те же** `NC_DB_PASSWORD` и `NC_ADMIN_PASSWORD` на повторных запусках. Генерируйте случайные значения в текущей сессии терминала, до записи скринкаста:

```bash
export NC_DB_PASSWORD="$(openssl rand -hex 24)"
export NC_ADMIN_PASSWORD="$(openssl rand -hex 24)"
```

Сохраните пароль `NC_ADMIN_PASSWORD` безопасно для входа в веб-интерфейс. Чтобы вставить его из буфера обмена Mac без вывода в терминал, используйте `printf %s "$NC_ADMIN_PASSWORD" | pbcopy`. Например, выполните `printf '%s\n' "$NC_ADMIN_PASSWORD"` **до скринкаста**, перенесите в менеджер паролей, затем очистите видимый вывод терминала (`clear`). Не записывайте пароли в README, git, .tfvars или .yml и не показывайте их на скринкасте.

Применить Ansible:

```bash
ansible-playbook -i ansible/inventory.ini ansible/site.yml
```

Повторить ту же команду, не перегенерируя пароли:

```bash
ansible-playbook -i ansible/inventory.ini ansible/site.yml
# Expected: failed=0; changed=0 for stable tasks.
```

Все действия на удалённом сервере во время установки выполняются **только модулями Ansible**. `ansible.builtin.command` используется только для Nextcloud `occ`; `shell`, `raw`, `script` не используются. Модули `community.postgresql.postgresql_user` и `postgresql_db` выполняются от `postgres`; `acl` устанавливается заранее.

## 3. Проверка DNS, HTTP и факта установки

```bash
IP="$(terraform -chdir=terraform output -raw vm_public_ip)"
echo "$IP"
dig +short files.vvot22.itiscl.ru
yc dns zone list-records vvot22-zone
curl -sI http://files.vvot22.itiscl.ru/
curl -sI "http://$IP/"
```

Проверки `curl` должны вернуть `HTTP/1.1 200` или `HTTP/1.1 302`. Если DNS долго обновляется, проверить с IP можно сразу. Откройте в браузере `http://files.vvot22.itiscl.ru/` и войдите пользователем **admin** с паролем из `NC_ADMIN_PASSWORD`. Веб-мастер установки не применяется.

**Что показать внутри ВМ на скринкасте (только чтение):**

```bash
IP="$(terraform -chdir=terraform output -raw vm_public_ip)"
ssh -i ~/.ssh/id_ed25519 ubuntu@"$IP"
# На ВМ:
sudo ls -ld /var/www/nextcloud /var/www/nextcloud-data
sudo cat /etc/apache2/sites-available/nextcloud.conf
ls -l /etc/apache2/sites-enabled/
sudo -u postgres psql -c '\l'
sudo -u postgres psql -c '\du'
sudo -u www-data php /var/www/nextcloud/occ status
exit
```

**Не показывайте** `config/config.php`, если в нём видны секреты; для демонстрации достаточно путей и списка БД. Никаких изменений на ВМ вручную — они все должны выполняться Ansible.

## 4. Удаление (последняя сцена скринкаста)

```bash
# На Mac, из корня проекта:
terraform -chdir=terraform destroy
# Подтвердите yes.
yc compute instance list --folder-id b1gpe7bdr7lts5g4ktpv
yc dns zone list-records vvot22-zone
```

Убедитесь, что запись `files.vvot22.itiscl.ru.` удалена, а исходная зона `vvot22-zone` сохранена. **Не удаляйте** вручную DNS-зону или ресурсы предыдущей лабораторной. Не удаляйте `terraform.tfstate` **до** завершения `terraform destroy`.

## 5. Как сдать

1. Опубликовать **этот проект** в **одном публичном Git-репозитории**. Не включать `inventory.ini`, `terraform.tfstate*`, `.terraform/`, пароли и ключи.
2. Записать скринкаст **до 15 минут** с голосом: `terraform apply` → `terraform output` → Ansible → повторные проверки → `dig`/браузер → структура Nextcloud/Apache/БД → `terraform destroy`.
3. Загрузить запись на Яндекс Диск, создать публичную ссылку.
4. Отправить две ссылки (Git-репозиторий и скринкаст) через форму **до 20 декабря 2026, 23:59:59 MSK**.

## Источники

- [Yandex Cloud: DNS data source](https://yandex.cloud/en/docs/terraform/data-sources/dns_zone)
- [Yandex Cloud: DNS recordset](https://yandex.cloud/en/docs/terraform/resources/dns_recordset)
- [Nextcloud: installation on Linux](https://docs.nextcloud.com/server/30/admin_manual/installation/source_installation.html)
- [Nextcloud: command-line installation](https://docs.nextcloud.com/server/30/admin_manual/installation/command_line_installation.html)
- [Nextcloud 30 archive](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.tar.bz2)
- [Ansible PostgreSQL DB module](https://docs.ansible.com/projects/ansible/latest/collections/community/postgresql/postgresql_db_module.html)
- [Ansible PostgreSQL user module](https://docs.ansible.com/projects/ansible/latest/collections/community/postgresql/postgresql_user_module.html)
