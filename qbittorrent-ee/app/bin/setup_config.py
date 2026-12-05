#!/usr/bin/env python3
"""Generate or update the qBittorrent configuration for the fnOS package.

The password is read from stdin so it never appears in the process arguments.
"""

import argparse
import base64
import hashlib
import os
import re
import sys
import tempfile

USERNAME_RE = re.compile(r"^[A-Za-z0-9_.-]{1,32}$")
SECTION_RE = re.compile(r"^\s*\[([^\]]+)\]\s*$")
BT_PORT_DEFAULT = 63219
PBKDF2_ITERATIONS = 100000
PBKDF2_KEYLEN = 64
SALT_LEN = 16


def fail(message):
    print(f"setup_config: {message}", file=sys.stderr)
    sys.exit(1)


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", required=True)
    parser.add_argument("--template", required=True)
    parser.add_argument("--port-file", required=True)
    parser.add_argument("--username", required=True)
    parser.add_argument("--port", required=True, type=int)
    parser.add_argument("--download-path", required=True)
    parser.add_argument("--bt-port", type=int, default=BT_PORT_DEFAULT)
    return parser.parse_args()


def read_password():
    data = sys.stdin.read()
    if data.endswith("\r\n"):
        data = data[:-2]
    elif data.endswith("\n"):
        data = data[:-1]
    return data


def validate(args, password):
    if not USERNAME_RE.fullmatch(args.username):
        fail("用户名格式不正确，只允许字母、数字、下划线、点和短横线，长度 1-32")

    if not (8 <= len(password) <= 64):
        fail("密码长度必须为 8-64 位")
    if any(char in password for char in "\r\n\x00"):
        fail("密码不能包含换行符或 NUL 字符")

    if not (1024 <= args.port <= 65535):
        fail("WebUI 端口必须在 1024-65535 之间")
    if args.port == args.bt_port:
        fail(f"WebUI 端口不能与 BT 监听端口 {args.bt_port} 相同")
    if not (1 <= args.bt_port <= 65535):
        fail("BT 端口不合法")

    if not args.download_path or "\n" in args.download_path or "\r" in args.download_path:
        fail("下载目录不合法")
    if not os.path.isabs(args.download_path):
        fail("下载目录必须是绝对路径")


def make_password_hash(password):
    salt = os.urandom(SALT_LEN)
    key = hashlib.pbkdf2_hmac(
        "sha512",
        password.encode("utf-8"),
        salt,
        PBKDF2_ITERATIONS,
        PBKDF2_KEYLEN,
    )
    return "@ByteArray({}:{})".format(
        base64.b64encode(salt).decode("ascii"),
        base64.b64encode(key).decode("ascii"),
    )


def find_section(lines, section):
    header_index = None
    for index, line in enumerate(lines):
        match = SECTION_RE.match(line.rstrip("\r\n"))
        if not match:
            continue
        if header_index is not None:
            return header_index, index
        if match.group(1).strip().lower() == section.lower():
            header_index = index
    if header_index is None:
        return None, None
    return header_index, len(lines)


def has_key(lines, section, key):
    start, end = find_section(lines, section)
    if start is None:
        return False
    for index in range(start + 1, end):
        raw = lines[index].rstrip("\r\n")
        if "=" not in raw:
            continue
        found = raw.split("=", 1)[0].strip()
        if found.lower() == key.lower():
            return True
    return False


def set_key(lines, section, key, value):
    start, end = find_section(lines, section)
    if start is None:
        if lines and not lines[-1].endswith(("\n", "\r")):
            lines[-1] += "\n"
        if lines and lines[-1].strip():
            lines.append("\n")
        lines.append(f"[{section}]\n")
        lines.append(f"{key}={value}\n")
        return

    for index in range(start + 1, end):
        raw = lines[index].rstrip("\r\n")
        if "=" not in raw:
            continue
        found = raw.split("=", 1)[0].strip()
        if found.lower() == key.lower():
            lines[index] = f"{key}={value}\n"
            return

    if end > 0 and not lines[end - 1].endswith(("\n", "\r")):
        lines[end - 1] += "\n"
    lines.insert(end, f"{key}={value}\n")


def build_fresh_config(args, password_hash):
    try:
        with open(args.template, encoding="utf-8") as template_file:
            text = template_file.read()
    except OSError as exc:
        fail(f"无法读取配置模板 {args.template}: {exc}")

    replacements = {
        "__WEBUI_PORT__": str(args.port),
        "__WEBUI_USERNAME__": args.username,
        "__PASSWORD_PBKDF2__": password_hash,
        "__DOWNLOAD_PATH__": args.download_path,
        "__BT_PORT__": str(args.bt_port),
    }
    for placeholder, value in replacements.items():
        text = text.replace(placeholder, value)
    return text


def build_updated_config(args, password_hash):
    try:
        with open(args.config, encoding="utf-8") as config_file:
            text = config_file.read()
    except OSError as exc:
        fail(f"无法读取已有配置 {args.config}: {exc}")

    if not text.strip():
        return build_fresh_config(args, password_hash)

    lines = text.splitlines(keepends=True)
    set_key(lines, "WebUI", "Port", str(args.port))
    set_key(lines, "WebUI", "Username", args.username)
    set_key(lines, "WebUI", "Password_PBKDF2", f'"{password_hash}"')
    if not has_key(lines, "WebUI", "Address"):
        set_key(lines, "WebUI", "Address", "*")
    set_key(lines, "LegalNotice", "Accepted", "true")
    # Keep qBittorrent from running config migrations that may rewrite or
    # ignore the [WebUI] credentials we just wrote.
    set_key(lines, "Meta", "MigrationVersion", "12")
    return "".join(lines)


def atomic_write(path, content, mode):
    directory = os.path.dirname(path) or "."
    os.makedirs(directory, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".qbt-config-", dir=directory)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as output:
            output.write(content)
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    except Exception:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def main():
    args = parse_args()
    password = read_password()
    validate(args, password)

    password_hash = make_password_hash(password)
    config_exists = os.path.exists(args.config)
    if config_exists:
        content = build_updated_config(args, password_hash)
    else:
        content = build_fresh_config(args, password_hash)

    try:
        atomic_write(args.config, content, 0o600)
        atomic_write(args.port_file, f"{args.port}\n", 0o644)
    except OSError as exc:
        fail(f"写入配置失败: {exc}")

    print(f"qBittorrent 配置已写入: {args.config}")
    print(f"WebUI 端口: {args.port}")
    print(f"WebUI 用户名: {args.username}")


if __name__ == "__main__":
    main()
