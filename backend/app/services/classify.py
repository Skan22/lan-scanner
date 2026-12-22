"""Guesses what kind of device this is. The strongest clue wins: gateway, name, ports, maker."""
import re

# (?<![a-z]) … (?![a-z]) = a whole word: "tv" matches "Samsung-TV" but not "tvshelf".
_NAMES = [
    ("printer", r"printer|laserjet|officejet|deskjet|epson|canon|brother|(?<![a-z])mfp(?![a-z])"),
    ("tv", r"(?<![a-z])(smart|google|apple|android|fire)?tv(?![a-z])|chromecast|bravia|roku"),
    ("phone", r"phone|ipad|(?<![a-z])android|galaxy|redmi|pixel|oneplus|huawei-p|oppo"),
    ("iot", r"cam(era)?(?![a-z])|(?<![a-z])esp(32|8266|[-_])|bulb|plug|sensor|thermostat|(?<![a-z])(hue|echo|nest)(?![a-z])|shelly|tasmota|sonoff"),
    ("computer", r"desktop|laptop|macbook|imac|thinkpad|raspberry|server|(?<![a-z])(pc|nas)(?![a-z])"),
    ("router", r"router|gateway|livebox|openwrt|access.?point"),
]
_PORTS = [
    ("phone", {62078}),  # iPhone sync
    ("printer", {9100, 631, 515}),
    ("tv", {8008, 8009}),  # Chromecast
    ("iot", {554, 1883}),  # camera video (RTSP), MQTT
    ("computer", {139, 445, 3389, 22}),  # Windows sharing, remote desktop, SSH
]
_VENDORS = [
    ("iot", r"espressif|tuya|hikvision|dahua|signify|philips lighting|shelly|nest labs|ring llc"),
    ("printer", r"epson|canon|brother|lexmark|kyocera|xerox"),
    ("tv", r"roku|vizio|tcl"),
    ("computer", r"dell|lenovo|intel|asustek|micro-star|gigabyte|raspberry|vmware|liteon|azurewave"),
    ("phone", r"xiaomi|oppo|vivo mobile|oneplus|realme"),
]


def classify(is_gateway: bool, hostname: str | None, vendor: str | None, open_ports: list[int]) -> str:
    if is_gateway:
        return "router"
    for clue, rules in ((hostname, _NAMES), (vendor, _VENDORS)):
        # The ports say more than the maker, less than the name.
        if rules is _VENDORS:
            for kind, ports in _PORTS:
                if ports & set(open_ports):
                    return kind
        for kind, pattern in rules:
            if clue and re.search(pattern, clue.lower()):
                return kind
    return "unknown"
