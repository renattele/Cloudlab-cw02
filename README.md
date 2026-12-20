# Контрольная работа № 2. Развёртывание Nextcloud в Yandex Cloud

Автоматизированное развёртывание **Nextcloud 30.0.17** на виртуальной машине Ubuntu 24.04 LTS в Yandex Cloud с помощью Terraform и Ansible (Apache 2.4 + PHP 8.3 + PostgreSQL 16).

## Зафиксированные версии ПО

- **Nextcloud:** `30.0.17` (официальный архив `nextcloud-30.0.17.tar.bz2`, проверка SHA-256)
- **ОС:** Ubuntu 24.04 LTS (`ubuntu-2404-lts` из Yandex Cloud Marketplace)
- **Веб-сервер:** Apache 2.4 (`apache2`, `libapache2-mod-php8.3`)
- **PHP:** 8.3 с расширениями `ctype`, `curl`, `dom`, `fileinfo`, `gd`, `intl`, `mbstring`, `openssl`, `posix`, `session`, `simplexml`, `xmlreader`, `xmlwriter`, `zip`, `pgsql`, `bcmath`, `gmp`
- **СУБД:** PostgreSQL 16 (`postgresql`, `postgresql-contrib`)
- **Коллекции Ansible:** `community.postgresql >= 2.0.0`, `community.general >= 8.0.0`

## Структура репозитория

```text
.
├── README.md                              # Инструкция по развёртыванию и проверке
├── terraform/                             # Единый root-модуль Terraform
│   ├── main.tf                            # VPC, подсеть, SG, ВМ, DNS A-запись, local_file inventory
│   ├── outputs.tf                         # vm_public_ip и URL-выводы
│   ├── inventory.ini.tftpl                # Шаблон для автогенерации ansible/inventory.ini
│   └── .terraform.lock.hcl                # Зафиксированные версии провайдеров
├── ansible/                               # Ansible Playbook и шаблоны
│   ├── ansible.cfg                        # Конфигурация Ansible
│   ├── requirements.yml                   # Зависимости коллекций Ansible Galaxy
│   ├── inventory.ini.example              # Пример статического инвентаря
│   ├── playbook.yml                       # Идемпотентная установка и настройка Nextcloud
│   └── templates/
│       ├── nextcloud.conf.j2              # Шаблон VirtualHost Apache 2.4
│       └── nextcloud-php.ini.j2           # Шаблон конфигурации PHP 8.3
```

## Предварительные требования

- Установлены `yc`, `terraform` (>= 1.8), `ansible-playbook`, `ansible-galaxy`, `dig`, `curl`, `openssl`.
- Есть пара SSH-ключей (публичный ключ указан в `locals.pub-key` в `terraform/main.tf`; при использовании нестандартного ключа добавьте его в `ssh-agent` через `ssh-add` или передайте `--private-key` при запуске `ansible-playbook`).
- В каталоге Yandex Cloud уже существует публичная DNS-зона `vvot<NN>.itiscl.ru` (для каталога `vvot12` имя ресурса зоны — `ru-itiscl-vvot12`, для остальных каталогов при смене `prefix` в `locals` автоматически используется имя зоны `<prefix>`).
- Перед развёртыванием в другом каталоге настройте пять локальных переменных (`folder_id`, `zone`, `prefix`, `domain`, `pub-key`) в `terraform/main.tf` (или переопределите их через локальный `terraform/override.tf`, исключённый из Git).
- Установлены коллекции Ansible:

```bash
ansible-galaxy collection install -r ansible/requirements.yml
```

## Развёртывание инфраструктуры (Terraform)

Все команды ниже выполняются **из корня репозитория**. Аутентификация выполняется через IAM-токен в переменной окружения `YC_TOKEN`.

```bash
export YC_TOKEN=$(yc iam create-token)
terraform -chdir=terraform init
terraform -chdir=terraform apply
```

После применения одной командой создаются:
- виртуальная сеть `<prefix>-nextcloud-network` и подсеть `<prefix>-nextcloud-subnet` (`192.168.10.0/24`);
- группа безопасности `<prefix>-nextcloud-sg` (входящие TCP 22, TCP 80; исходящий ANY);
- прерываемая ВМ `<prefix>-nextcloud-vm` (`standard-v3`, 4 vCPU, 100%, 8 ГБ RAM, `network-ssd` 20 ГБ, Ubuntu 24.04 LTS, публичный IPv4);
- A-запись `files.vvot<NN>.itiscl.ru.` в существующей DNS-зоне;
- файл инвентаря `ansible/inventory.ini` (автоматически генерируется ресурсом `local_file` из шаблона `terraform/inventory.ini.tftpl` и исключён из Git).

Проверка DNS-записи:

```bash
dig +short files.vvot12.itiscl.ru
yc dns zone list-records ru-itiscl-vvot12
```

## Установка и настройка Nextcloud (Ansible)

1. Убедитесь, что `ansible/inventory.ini` сгенерирован автоматически после `terraform apply` (при `terraform destroy` файл удаляется):

```bash
cat ansible/inventory.ini
```

2. Задайте пароли базы данных и администратора Nextcloud через переменные окружения (в репозитории секреты не хранятся; не выводите пароли в открытые логи или запись экрана):

```bash
export NEXTCLOUD_DB_PASS="$(openssl rand -hex 16)"
export NEXTCLOUD_ADMIN_PASS="$(openssl rand -hex 16)"
```

3. Запустите Ansible Playbook из каталога `ansible/`:

```bash
(cd ansible && ansible-playbook playbook.yml)
```

4. Повторный запуск подтверждает идемпотентность (`failed=0`, `changed=0`):

```bash
(cd ansible && ansible-playbook playbook.yml)
```

## Проверка работы Nextcloud

```bash
VM_IP=$(terraform -chdir=terraform output -raw vm_public_ip)
curl -sI http://files.vvot12.itiscl.ru/
curl -sI "http://${VM_IP}/"
```

Оба запроса возвращают HTTP `302` (редирект на `/index.php/login`) или `200`, а в браузере открывается страница входа Nextcloud. Вход выполняется под учётной записью `admin` и паролем из `NEXTCLOUD_ADMIN_PASS`.

## Удаление облачных ресурсов

```bash
export YC_TOKEN=$(yc iam create-token)
terraform -chdir=terraform destroy
```
