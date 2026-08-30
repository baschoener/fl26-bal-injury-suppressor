from __future__ import annotations

import struct
import sys
import tempfile
from pathlib import Path

from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from lupa import LuaError, LuaRuntime


ROOT = Path(__file__).resolve().parents[1]
MODULE = (
    ROOT
    / "modules"
    / "FL26-BAL-Injury-Suppressor"
    / "FL26-BAL-Injury-Suppressor.lua"
)
BASE = 0x140000000
CAVE = 0x02400000  # deliberately farther than rel32 range from FL_2026.exe
SERIOUS_RVA = 0x481A83
RECOVERABLE_RVA = 0x481F89
SERIOUS_STOLEN_LEN = 15
RECOVERABLE_STOLEN_LEN = 19
RECOVERABLE_OFFSET = RECOVERABLE_RVA - SERIOUS_RVA
HOOK_SPAN_LEN = RECOVERABLE_OFFSET + RECOVERABLE_STOLEN_LEN

SERIOUS_CONTEXT = bytes.fromhex(
    "83 bc d3 cc 0d 00 00 03 75 5d 4b 8d 0c 40 "
    "c7 84 d3 e0 0d 00 00 01 00 00 00 "
    "8b 44 cb 10 89 84 d3 e4 0d 00 00"
)
RECOVERABLE_CONTEXT = bytes.fromhex(
    "45 33 c0 8b d0 e8 8b 33 44 00 85 c0 74 34 "
    "c6 84 fb dc 0d 00 00 01 "
    "8b 44 f3 10 89 84 fb e4 0d 00 00"
)


def latin1(data: bytes) -> str:
    return data.decode("latin-1")


def raw(value: str) -> bytes:
    return value.encode("latin-1")


class MockMemory:
    def __init__(
        self,
        lua: LuaRuntime,
        mutate_serious: bool = False,
        fail_before_copy_at: int | None = None,
        misread_after_write_at: int | None = None,
    ) -> None:
        self.lua = lua
        self.data: dict[int, int] = {}
        self.allocations = 0
        self.logs: list[str] = []
        self.writes: list[tuple[int, int]] = []
        self.fail_before_copy_at = fail_before_copy_at
        self.misread_after_write_at = misread_after_write_at
        self._misread_at: int | None = None
        self._misread_length: int | None = None
        self._put(
            BASE + SERIOUS_RVA,
            bytes((offset * 37 + 11) & 0xFF for offset in range(HOOK_SPAN_LEN)),
        )
        self._put(BASE + SERIOUS_RVA - 14, SERIOUS_CONTEXT)
        self._put(BASE + RECOVERABLE_RVA - 14, RECOVERABLE_CONTEXT)
        if mutate_serious:
            self.data[BASE + SERIOUS_RVA] ^= 1
        self.hook_span_original = bytes(
            self.data.get(BASE + SERIOUS_RVA + offset, 0)
            for offset in range(HOOK_SPAN_LEN)
        )

    def _put(self, address: int, data: bytes) -> None:
        for offset, byte in enumerate(data):
            self.data[address + offset] = byte

    def read(self, address: float, length: float) -> str:
        start = int(address)
        count = int(length)
        payload = bytes(self.data.get(start + i, 0) for i in range(count))
        if (
            self._misread_length is not None
            and start == self._misread_at
            and count == self._misread_length
        ):
            self._misread_at = None
            self._misread_length = None
            payload = bytes([payload[0] ^ 1]) + payload[1:]
        return latin1(payload)

    def write(self, address: float, value: str) -> None:
        start = int(address)
        payload = raw(value)
        self.writes.append((start, len(payload)))
        if self.fail_before_copy_at == start:
            self.fail_before_copy_at = None
            raise RuntimeError("injected protection failure before copy")
        self._put(start, payload)
        if self.misread_after_write_at == start:
            self.misread_after_write_at = None
            self._misread_at = start
            self._misread_length = len(payload)

    def safe_search(self, value: str, start: float, finish: float):
        needle = raw(value)
        begin = int(start)
        end = int(finish)
        if end - begin < len(needle):
            return None
        for address in range(begin, end - len(needle) + 1):
            if all(self.data.get(address + i) == byte for i, byte in enumerate(needle)):
                return address
        return None

    @staticmethod
    def pack(fmt: str, value) -> str:
        formats = {
            "u32": "<I",
            "i32": "<i",
            "u64": "<Q",
            "i64": "<q",
        }
        return latin1(struct.pack(formats[fmt], int(value)))

    @staticmethod
    def unpack(fmt: str, value: str):
        formats = {
            "u32": "<I",
            "i32": "<i",
            "u64": "<Q",
            "i64": "<q",
        }
        return struct.unpack(formats[fmt], raw(value))[0]

    @staticmethod
    def hex(value) -> str:
        if isinstance(value, str):
            return raw(value).hex()
        return f"0x{int(value):x}"

    def get_process_info(self):
        return self.lua.table_from({"base": BASE, "sections": self.lua.table()})

    def allocate_codecave(self, length: float):
        self.allocations += 1
        if self.allocations > 1:
            raise AssertionError("unexpected second codecave allocation")
        self._put(CAVE, bytes(int(length)))
        return CAVE

    def lua_table(self):
        return self.lua.table_from(
            {
                "read": self.read,
                "write": self.write,
                "safe_search": self.safe_search,
                "pack": self.pack,
                "unpack": self.unpack,
                "hex": self.hex,
                "get_process_info": self.get_process_info,
                "allocate_codecave": self.allocate_codecave,
            }
        )


def sider_environment(lua: LuaRuntime, memory: MockMemory):
    """Build the restricted module environment exposed by Sider 7.3.3."""
    globals_ = lua.globals()
    environment = lua.table()
    for name in (
        "assert",
        "table",
        "pairs",
        "ipairs",
        "string",
        "math",
        "tonumber",
        "tostring",
        "unpack",
        "error",
        "_VERSION",
        "type",
        "io",
        "collectgarbage",
        "jit",
    ):
        value = globals_[name]
        if value is not None:
            environment[name] = value
    if environment["unpack"] is None:
        environment["unpack"] = globals_.table["unpack"]

    restricted_os = lua.table()
    for name in ("time", "clock", "date"):
        restricted_os[name] = globals_.os[name]
    environment.os = restricted_os
    environment.memory = memory.lua_table()
    environment.log = memory.logs.append
    environment._G = environment
    assert environment["pcall"] is None
    assert environment["xpcall"] is None
    return environment


def execute_module(lua: LuaRuntime, environment):
    loader = lua.eval(
        """function(source, environment)
            local chunk, message = load(source, "@FL26-BAL-Injury-Suppressor.lua", "t", environment)
            if not chunk then error(message) end
            return chunk()
        end"""
    )
    return loader(MODULE.read_text(encoding="utf-8"), environment)


def load_and_init(
    lua: LuaRuntime,
    memory: MockMemory,
    enabled: bool | None = None,
    config_text: str | None = None,
):
    callbacks: dict[str, object] = {}

    def register(name, function) -> None:
        callbacks[str(name)] = function

    def initialize(sider_root: Path):
        ctx = lua.table_from(
            {
                "sider_dir": str(sider_root) + "\\",
                "register": register,
            }
        )
        module = execute_module(lua, sider_environment(lua, memory))
        module["init"](ctx)
        return module, callbacks

    if enabled is None and config_text is None:
        return initialize(ROOT / "missing-test-root")

    with tempfile.TemporaryDirectory(prefix="fl26-bis-") as temp:
        sider_root = Path(temp)
        config_dir = sider_root / "modules" / "FL26-BAL-Injury-Suppressor"
        config_dir.mkdir(parents=True)
        if config_text is None:
            config_text = (
                f"enabled = {1 if enabled else 0}\n"
                "pass_percent = 10\n"
                "show_overlay = 1\n"
            )
        (config_dir / "FL26-BAL-Injury-Suppressor.ini").write_text(
            config_text,
            encoding="utf-8",
        )
        return initialize(sider_root)


def assert_jump(memory: MockMemory, site: int, span: int, target: int) -> None:
    patch = raw(memory.read(site, span))
    assert patch[:6] == bytes.fromhex("ff 25 00 00 00 00")
    assert struct.unpack("<Q", patch[6:14])[0] == target
    assert patch[14:] == b"\x90" * (span - 14)


def verify_native_code(memory: MockMemory) -> None:
    assert_jump(memory, BASE + SERIOUS_RVA, 15, CAVE)
    assert_jump(memory, BASE + RECOVERABLE_RVA, 19, CAVE + 0x80)
    assert raw(memory.read(CAVE + 0x340, 8)) == b"FL26BIS1"
    assert struct.unpack("<Q", raw(memory.read(CAVE + 0x318, 8)))[0] == BASE + 0x481A92
    assert struct.unpack("<Q", raw(memory.read(CAVE + 0x320, 8)))[0] == BASE + 0x481F9C
    assert struct.unpack("<I", raw(memory.read(CAVE + 0x314, 4)))[0] == 10
    hook_span = raw(memory.read(BASE + SERIOUS_RVA, HOOK_SPAN_LEN))
    assert hook_span[SERIOUS_STOLEN_LEN:RECOVERABLE_OFFSET] == (
        memory.hook_span_original[SERIOUS_STOLEN_LEN:RECOVERABLE_OFFSET]
    )
    game_writes = [
        item for item in memory.writes if BASE <= item[0] < BASE + 0x10000000
    ]
    assert game_writes == [
        (BASE + SERIOUS_RVA, HOOK_SPAN_LEN),
    ], game_writes

    md = Cs(CS_ARCH_X86, CS_MODE_64)
    serious = list(md.disasm(raw(memory.read(CAVE, 64)), CAVE))
    recoverable = list(md.disasm(raw(memory.read(CAVE + 0x80, 72)), CAVE + 0x80))
    helper = list(md.disasm(raw(memory.read(CAVE + 0x100, 80)), CAVE + 0x100))

    assert serious[0].mnemonic == "pushfq"
    assert serious[1].mnemonic == "call" and serious[1].op_str == hex(CAVE + 0x100)
    assert serious[2].mnemonic == "jb", serious[2]
    assert sum(i.mnemonic == "mov" and "0xde0" in i.op_str for i in serious) == 2
    assert recoverable[0].mnemonic == "pushfq"
    assert recoverable[1].mnemonic == "call" and recoverable[1].op_str == hex(CAVE + 0x100)
    assert recoverable[2].mnemonic == "jb", recoverable[2]
    assert sum(i.mnemonic == "mov" and "0xddc" in i.op_str for i in recoverable) == 2
    assert [i.mnemonic for i in helper[-4:]] == ["pop", "pop", "pop", "ret"]
    assert any(i.mnemonic == "rdtsc" for i in helper)
    assert any(i.mnemonic == "div" and i.op_str == "ecx" for i in helper)


def verify_rng() -> None:
    state = 0x7A4C93D1
    passed = 0
    samples = 1_000_000
    for _ in range(samples):
        state ^= (state << 13) & 0xFFFFFFFF
        state ^= state >> 17
        state ^= (state << 5) & 0xFFFFFFFF
        state &= 0xFFFFFFFF
        if state % 100 < 10:
            passed += 1
    ratio = passed / samples
    assert 0.098 <= ratio <= 0.102, ratio
    print(f"RNG sanity: {passed}/{samples} passed ({ratio:.4%})")


def main() -> int:
    # Syntax + fresh install.
    lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
    lua.compile(MODULE.read_text(encoding="utf-8"))
    memory = MockMemory(lua)
    _, callbacks = load_and_init(lua, memory)
    assert memory.allocations == 1
    assert "overlay_on" in callbacks
    verify_native_code(memory)

    # A disabled hot reload must reject the already-patched sites instead of
    # replacing the Lua state while the native hooks remain active.
    try:
        load_and_init(lua, memory, enabled=False)
    except LuaError as error:
        assert "signature mismatch" in str(error)
    else:
        raise AssertionError("hot reload unexpectedly accepted")
    assert memory.allocations == 1

    # A fresh disabled launch must install no cave and write no game code.
    disabled_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
    disabled_memory = MockMemory(disabled_lua)
    _, disabled_callbacks = load_and_init(disabled_lua, disabled_memory, enabled=False)
    assert disabled_memory.allocations == 0
    assert not [
        item for item in disabled_memory.writes if BASE <= item[0] < BASE + 0x10000000
    ]
    assert "overlay_on" in disabled_callbacks

    # A changed executable must fail before allocating or patching anything.
    bad_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
    bad_memory = MockMemory(bad_lua, mutate_serious=True)
    try:
        load_and_init(bad_lua, bad_memory)
    except LuaError as error:
        assert "signature mismatch" in str(error)
    else:
        raise AssertionError("changed executable unexpectedly accepted")
    assert bad_memory.allocations == 0

    # Sider's memory.write performs every protection check before one copy. A
    # protection failure on our combined span must therefore leave it intact.
    failed_write_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
    failed_write_memory = MockMemory(
        failed_write_lua,
        fail_before_copy_at=BASE + SERIOUS_RVA,
    )
    hook_span_before = raw(
        failed_write_memory.read(BASE + SERIOUS_RVA, HOOK_SPAN_LEN)
    )
    try:
        load_and_init(failed_write_lua, failed_write_memory)
    except (LuaError, RuntimeError) as error:
        assert "injected protection failure before copy" in str(error)
    else:
        raise AssertionError("injected protection failure unexpectedly succeeded")
    assert (
        raw(failed_write_memory.read(BASE + SERIOUS_RVA, HOOK_SPAN_LEN))
        == hook_span_before
    )

    # Force the verification-failure path with one transient false read. The
    # ownership check then sees the exact completed patch and must restore the
    # entire original span before the module surfaces the error.
    rollback_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
    rollback_memory = MockMemory(
        rollback_lua,
        misread_after_write_at=BASE + SERIOUS_RVA,
    )
    hook_span_before = raw(rollback_memory.read(BASE + SERIOUS_RVA, HOOK_SPAN_LEN))
    try:
        load_and_init(rollback_lua, rollback_memory)
    except LuaError as error:
        assert "rollback verified" in str(error)
    else:
        raise AssertionError("injected readback failure unexpectedly succeeded")
    assert (
        raw(rollback_memory.read(BASE + SERIOUS_RVA, HOOK_SPAN_LEN))
        == hook_span_before
    )

    # Both documented endpoint thresholds must reach the native cave intact.
    for percent in (0, 100):
        endpoint_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
        endpoint_memory = MockMemory(endpoint_lua)
        load_and_init(
            endpoint_lua,
            endpoint_memory,
            config_text=(
                "enabled = 1\n"
                f"pass_percent = {percent}\n"
                "show_overlay = 0\n"
            ),
        )
        stored = struct.unpack(
            "<I", raw(endpoint_memory.read(CAVE + 0x314, 4))
        )[0]
        assert stored == percent, (percent, stored)

    # Invalid values must fail before cave allocation or native writes.
    for invalid_config in (
        "enabled = definitely_off\npass_percent = 10\nshow_overlay = 1\n",
        "enabled = 1\npass_percent = nan\nshow_overlay = 1\n",
        "enabled = 1\npass_percent = 10.5\nshow_overlay = 1\n",
        "enabled = 1\npass_percent = 101\nshow_overlay = 1\n",
        "enabled = 1\npass_percent = 10\nshow_overlay = maybe\n",
    ):
        invalid_lua = LuaRuntime(unpack_returned_tuples=True, encoding="latin-1")
        invalid_memory = MockMemory(invalid_lua)
        try:
            load_and_init(
                invalid_lua,
                invalid_memory,
                config_text=invalid_config,
            )
        except LuaError:
            pass
        else:
            raise AssertionError(f"invalid config unexpectedly accepted: {invalid_config!r}")
        assert invalid_memory.allocations == 0
        assert not [
            item
            for item in invalid_memory.writes
            if BASE <= item[0] < BASE + 0x10000000
        ]

    verify_rng()
    print("Lua syntax: OK")
    print("Sider 7.3.3 restricted-global sandbox: OK")
    print("Fresh install simulation: OK")
    print("Absolute trampoline and displaced-instruction layout: OK")
    print("Disabled hot-reload fail-closed guard: OK")
    print("Fresh disabled launch: OK")
    print("Unsupported-build fail-closed guard: OK")
    print("Single-span protection failure leaves code unchanged: OK")
    print("Ownership-checked span rollback: OK")
    print("Native pass-branch direction: OK")
    print("0% and 100% cave thresholds: OK")
    print("Malformed configuration fail-closed guard: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
