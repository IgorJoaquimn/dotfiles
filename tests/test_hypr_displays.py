import importlib.machinery
import importlib.util
import shutil
import subprocess
import unittest
from pathlib import Path

SCRIPT_PATH = Path(__file__).resolve().parent.parent / ".local" / "bin" / "hypr-displays"


def _load_module():
    loader = importlib.machinery.SourceFileLoader("hypr_displays", str(SCRIPT_PATH))
    spec = importlib.util.spec_from_loader("hypr_displays", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


hd = _load_module()


def _make_monitor(
    name="DP-1",
    width=1920,
    height=1080,
    refresh=60.0,
    x=0,
    y=0,
    scale=1.0,
    transform=0,
    disabled=False,
    index=0,
    available_modes=None,
    model="",
    description="",
):
    data = {
        "name": name,
        "width": width,
        "height": height,
        "refreshRate": refresh,
        "x": x,
        "y": y,
        "scale": scale,
        "transform": transform,
        "disabled": disabled,
        "model": model,
        "description": description,
        "availableModes": available_modes or [],
    }
    return hd.MonitorModel(data, index)


class TestModeFormatting(unittest.TestCase):
    def test_format_mode_integer_refresh(self):
        self.assertEqual(hd.format_mode(1920, 1080, 60), "1920x1080@60.00")

    def test_format_mode_fractional_refresh(self):
        self.assertEqual(hd.format_mode(3840, 2160, 59.997), "3840x2160@60.00")
        self.assertEqual(hd.format_mode(2560, 1440, 143.912), "2560x1440@143.91")

    def test_parse_mode_string_with_hz(self):
        self.assertEqual(hd.parse_mode_string("3840x2160@60.00Hz"), (3840, 2160, 60.0))

    def test_parse_mode_string_without_hz_and_whitespace(self):
        self.assertEqual(hd.parse_mode_string("  1920x1080@144.00  "), (1920, 1080, 144.0))

    def test_format_parse_roundtrip(self):
        formatted = hd.format_mode(2560, 1600, 120.0)
        self.assertEqual(hd.parse_mode_string(formatted), (2560, 1600, 120.0))

    def test_parse_mode_string_invalid_raises(self):
        with self.assertRaises(ValueError):
            hd.parse_mode_string("invalid-mode")


class TestFormatWsRanges(unittest.TestCase):
    def test_empty(self):
        self.assertEqual(hd.format_ws_ranges([]), "nenhum")

    def test_single(self):
        self.assertEqual(hd.format_ws_ranges([4]), "4")

    def test_contiguous(self):
        self.assertEqual(hd.format_ws_ranges([1, 2, 3, 4, 5]), "1-5")

    def test_unsorted_contiguous(self):
        self.assertEqual(hd.format_ws_ranges([5, 3, 4, 2]), "2-5")

    def test_mixed_gaps(self):
        self.assertEqual(hd.format_ws_ranges([1, 2, 3, 5, 7, 8, 9]), "1-3, 5, 7-9")

    def test_all_disjoint(self):
        self.assertEqual(hd.format_ws_ranges([2, 4, 6, 8, 10]), "2, 4, 6, 8, 10")

    def test_single_then_range(self):
        self.assertEqual(hd.format_ws_ranges([1, 4, 5, 6, 10]), "1, 4-6, 10")


class TestNormalizeMonitorPositions(unittest.TestCase):
    def test_empty_list(self):
        self.assertEqual(hd.normalize_monitor_positions([]), [])

    def test_negative_coords_shifted_to_origin(self):
        m1 = _make_monitor("eDP-1", x=-1920, y=-540, index=0)
        m2 = _make_monitor("DP-1", x=0, y=0, index=1)
        result = hd.normalize_monitor_positions([m1, m2])
        self.assertIs(result[0], m1)
        self.assertEqual((m1.x, m1.y), (0, 0))
        self.assertEqual((m2.x, m2.y), (1920, 540))

    def test_positive_offset_shifted_to_origin(self):
        m1 = _make_monitor("DP-1", x=500, y=200, index=0)
        m2 = _make_monitor("DP-2", x=2420, y=200, index=1)
        hd.normalize_monitor_positions([m1, m2])
        self.assertEqual((m1.x, m1.y), (0, 0))
        self.assertEqual((m2.x, m2.y), (1920, 0))

    def test_mixed_axes_independent_mins(self):
        m1 = _make_monitor("DP-1", x=-100, y=300, index=0)
        m2 = _make_monitor("DP-2", x=400, y=-50, index=1)
        hd.normalize_monitor_positions([m1, m2])
        self.assertEqual((m1.x, m1.y), (0, 350))
        self.assertEqual((m2.x, m2.y), (500, 0))

    def test_already_normalized(self):
        m1 = _make_monitor("DP-1", x=0, y=0, index=0)
        m2 = _make_monitor("DP-2", x=1920, y=100, index=1)
        hd.normalize_monitor_positions([m1, m2])
        self.assertEqual((m1.x, m1.y), (0, 0))
        self.assertEqual((m2.x, m2.y), (1920, 100))


class TestMonitorModel(unittest.TestCase):
    def test_logical_dimensions_with_scale_and_transform(self):
        m = _make_monitor(width=3840, height=2160, scale=1.5, transform=0)
        self.assertEqual(m.logical_width, 2560)
        self.assertEqual(m.logical_height, 1440)

        m.transform = 1
        self.assertEqual(m.logical_width, 1440)
        self.assertEqual(m.logical_height, 2560)

        m.transform = 2
        self.assertEqual(m.logical_width, 2560)
        self.assertEqual(m.logical_height, 1440)

        m.transform = 3
        self.assertEqual(m.logical_width, 1440)
        self.assertEqual(m.logical_height, 2560)

    def test_profile_dict_roundtrip(self):
        modes = ["1920x1080@60.00Hz", "2560x1440@144.00Hz"]
        m = _make_monitor(
            name="DP-1",
            width=2560,
            height=1440,
            refresh=144.0,
            x=1920,
            y=100,
            scale=1.25,
            transform=1,
            disabled=False,
            available_modes=modes,
        )
        d = m.to_profile_dict()
        m2 = _make_monitor(name="DP-1", available_modes=modes)
        m2.apply_profile_dict(d)
        self.assertEqual((m2.width, m2.height, m2.refresh), (2560, 1440, 144.0))
        self.assertEqual((m2.x, m2.y), (1920, 100))
        self.assertEqual(m2.scale, 1.25)
        self.assertEqual(m2.transform, 1)
        self.assertFalse(m2.disabled)


class TestGenerateMonitorsLua(unittest.TestCase):
    def _assert_valid_lua(self, lua_src: str):
        luac = shutil.which("luac")
        if luac:
            proc = subprocess.run(
                [luac, "-p", "-"],
                input=lua_src,
                text=True,
                capture_output=True,
            )
            self.assertEqual(
                proc.returncode,
                0,
                f"luac syntax check failed: {proc.stderr}\n--- Lua ---\n{lua_src}",
            )
            return
        lua = shutil.which("lua")
        if lua:
            proc = subprocess.run(
                [lua, "-e", "assert(load(io.read('*a')))"],
                input=lua_src,
                text=True,
                capture_output=True,
            )
            self.assertEqual(
                proc.returncode,
                0,
                f"lua load() syntax check failed: {proc.stderr}\n--- Lua ---\n{lua_src}",
            )

    def test_active_and_disabled_monitors(self):
        m1 = _make_monitor(
            name="DP-1",
            width=3840,
            height=2160,
            refresh=60.0,
            x=0,
            y=0,
            scale=1.5,
            transform=0,
            disabled=False,
            index=0,
        )
        m2 = _make_monitor(
            name="eDP-1",
            width=1920,
            height=1080,
            refresh=60.0,
            x=2560,
            y=0,
            scale=1.0,
            transform=0,
            disabled=True,
            index=1,
        )
        ws_map = {1: "DP-1", 2: "DP-1", 5: "eDP-1"}
        lua_src = hd.generate_monitors_lua_from_state([m1, m2], ws_map, persistent_ws=False)

        self.assertIn('output    = "DP-1",', lua_src)
        self.assertIn('mode      = "3840x2160@60.00",', lua_src)
        self.assertIn('position  = "0x0",', lua_src)
        self.assertIn("scale     = 1.5,", lua_src)
        self.assertNotIn("transform =", lua_src)
        self.assertIn('hl.monitor({ output = "eDP-1", disable = true })', lua_src)
        # Disabled monitor should not receive workspace rules
        self.assertNotIn('monitor    = "eDP-1"', lua_src)
        self._assert_valid_lua(lua_src)

    def test_non_zero_transform(self):
        m = _make_monitor(
            name="HDMI-A-1",
            width=1920,
            height=1080,
            refresh=75.0,
            x=0,
            y=0,
            scale=1.0,
            transform=3,
        )
        lua_src = hd.generate_monitors_lua_from_state([m], {1: "HDMI-A-1"}, persistent_ws=False)
        self.assertIn("transform = 3,", lua_src)
        self._assert_valid_lua(lua_src)

    def test_workspace_default_and_persistent_false(self):
        m1 = _make_monitor(name="DP-1", index=0)
        m2 = _make_monitor(name="DP-2", x=1920, index=1)
        ws_map = {3: "DP-1", 1: "DP-1", 2: "DP-1", 6: "DP-2", 4: "DP-2"}
        lua_src = hd.generate_monitors_lua_from_state([m1, m2], ws_map, persistent_ws=False)

        # First sorted workspace on DP-1 is 1 -> default = true, persistent = false
        expected_ws1 = "\n".join(
            [
                "hl.workspace_rule({",
                '    workspace  = "1",',
                '    monitor    = "DP-1",',
                "    default    = true,",
                "    persistent = false,",
                "})",
            ]
        )
        # Second workspace on DP-1 is 2 -> default = false, no persistent line
        expected_ws2 = "\n".join(
            [
                "hl.workspace_rule({",
                '    workspace  = "2",',
                '    monitor    = "DP-1",',
                "    default    = false,",
                "})",
            ]
        )
        # First sorted workspace on DP-2 is 4 -> default = true, persistent = false
        expected_ws4 = "\n".join(
            [
                "hl.workspace_rule({",
                '    workspace  = "4",',
                '    monitor    = "DP-2",',
                "    default    = true,",
                "    persistent = false,",
                "})",
            ]
        )
        self.assertIn(expected_ws1, lua_src)
        self.assertIn(expected_ws2, lua_src)
        self.assertIn(expected_ws4, lua_src)
        self._assert_valid_lua(lua_src)

    def test_workspace_persistent_true(self):
        m1 = _make_monitor(name="DP-1", index=0)
        ws_map = {1: "DP-1", 2: "DP-1"}
        lua_src = hd.generate_monitors_lua_from_state([m1], ws_map, persistent_ws=True)

        expected_ws1 = "\n".join(
            [
                "hl.workspace_rule({",
                '    workspace  = "1",',
                '    monitor    = "DP-1",',
                "    default    = true,",
                "    persistent = true,",
                "})",
            ]
        )
        expected_ws2 = "\n".join(
            [
                "hl.workspace_rule({",
                '    workspace  = "2",',
                '    monitor    = "DP-1",',
                "    default    = false,",
                "    persistent = true,",
                "})",
            ]
        )
        self.assertIn(expected_ws1, lua_src)
        self.assertIn(expected_ws2, lua_src)
        self._assert_valid_lua(lua_src)


if __name__ == "__main__":
    unittest.main()
