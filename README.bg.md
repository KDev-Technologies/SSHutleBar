# SshuttleBar

[English](README.md) · **Български**

Малко приложение за menu bar-а на macOS (като иконата на VPN), което пуска и спира
[sshuttle](https://github.com/sshuttle/sshuttle) към запазени сървъри.

## Изисквания
- macOS 13 (Ventura) или по-нов
- Xcode Command Line Tools: `xcode-select --install`
- sshuttle: `brew install sshuttle`

## Инсталиране
```bash
cd SshuttleBar
./build.sh install
```
Приложението се копира в `/Applications` и се стартира. В менюто горе вдясно се появява икона.

## Сваляне на готов билд
GitHub Actions билдва приложението при всеки push. Отвори
[Build workflow-а](https://github.com/KDev-Technologies/SSHutleBar/actions/workflows/build.yml),
избери последния успешен run и свали `SshuttleBar.zip` от **Artifacts** (трябва да си влязъл в GitHub).
Премести приложението в `/Applications` и махни карантината, защото подписът е само ad-hoc:
```bash
xattr -dr com.apple.quarantine /Applications/SshuttleBar.app
```
За ръчно пускане на билд използвай **Run workflow** на същата страница.

## Иконата
| Икона | Състояние |
|---|---|
| 🌐 network | не е свързан |
| ⟳ стрелки | свързване |
| 🛡 щит с катинар | свързан |
| ⚠︎ триъгълник | грешка (детайли в „Лог…“) |

## Използване
- **Управление на сървъри…** – добавяш/редактираш/изтриваш сървъри (запазват се автоматично
  в `~/Library/Application Support/SshuttleBar/servers.json`).
- Клик на сървър в менюто → свързва (ако вече си свързан към друг, превключва).
- **Прекъсни** (⌘D) спира тунела и възстановява мрежовите настройки.
- **Стартирай при вход** – пуска се автоматично след login.

### Полета
- **Подмрежи** – какво да минава през тунела. `0/0` = целият трафик; или напр. `10.0.0.0/8 192.168.5.0/24`.
- **DNS** – DNS заявките също минават през сървъра.
- **Изключи** – подмрежи, които да НЕ минават през тунела (напр. локалната мрежа).
- **SSH ключ** – ако е празно, се ползват ssh-agent и `~/.ssh/config` (може и Host алиас от config-а като хост).

## Пароли
sshuttle има нужда от `sudo` за firewall правилата, затова при свързване се появява прозорец
за паролата на Mac-а. Ако ssh иска парола или потвърждение на нов host key – също прозорец.

По желание, за да не пита за sudo парола всеки път:
```bash
sshuttle --sudoers-no-modify | sudo tee /etc/sudoers.d/sshuttle
sudo chmod 440 /etc/sudoers.d/sshuttle
```
(Прегледай изхода преди да го запишеш; правилото важи за конкретния път до sshuttle.)
