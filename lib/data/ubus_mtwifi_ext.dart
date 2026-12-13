import 'dart:convert';

import 'models.dart';
import 'ubus_client.dart';

extension UbusMtwifiExtensions on UbusClient {
  static const _luaLibrary = r'''
local available, wifi = pcall(require, "mtkwifi")
local json_ok, json = pcall(require, "luci.jsonc")
if not json_ok then json = require("luci.json") end
local function emit(value) io.write(json.stringify(value)) end
if not available then emit({installed=false}); return end
local function token(value, index, fallback)
  local position = 1
  for entry in (tostring(value or "") .. ";"):gmatch("(.-);") do
    if position == index then
      if entry == "" then return fallback end
      return entry
    end
    position = position + 1
  end
  return fallback
end
local function quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end
local function run(command)
  local status = os.execute(command .. " >/dev/null 2>&1")
  assert(status == 0 or status == true, "mtwifi command failed")
end
local function load_profile(path)
  local profile = assert(wifi.load_profile(path), "mtwifi profile missing")
  local file = assert(io.open(path, "r"), "mtwifi profile unreadable")
  for line in file:lines() do
    local field, value = line:gsub("\r$", ""):match("^%s*([^=]-)%s*=(.*)$")
    if field and (field:match("^SSID%d+$") or field:match("^WPAPSK%d+$")) then
      profile[field] = value
    end
  end
  file:close()
  return profile
end
''';

  static const _readScript = r'''
local result = {}
for _, dev in ipairs(wifi.get_all_devs() or {}) do
  local profile = load_profile(dev.profile)
  local config = {}
  for _, field in ipairs({"BssidNum", "WirelessMode", "Channel", "HT_BW",
      "VHT_BW", "HT_BSSCoexistence", "CountryCode", "TxPower", "AuthMode",
      "EncrypType", "HideSSID"}) do
    config[field] = profile[field]
  end
  local vifs = {}
  for _, vif in ipairs(dev.vifs or {}) do
    local index = tonumber(vif.vifidx)
    if index then
      config["SSID" .. index] = profile["SSID" .. index]
      config["WPAPSK" .. index] = profile["WPAPSK" .. index]
      vifs[#vifs + 1] = {vifname=vif.vifname, vifidx=index, state=vif.state or "down"}
    end
  end
  result[#result + 1] = {devname=dev.devname, config=config, vifs=vifs}
end
emit({installed=true, devices=result})
''';

  static const _findInterface = r'''
local dev = assert((wifi.get_all_devs() or {})[input.device], "mtwifi device missing")
local vif = assert((dev.vifs or {})[input.ifname], "mtwifi interface missing")
assert(vif.vifname == input.ifname, "mtwifi interface mismatch")
local index = assert(tonumber(vif.vifidx), "mtwifi index missing")
''';

  static const _saveScript = r'''
local profile = load_profile(dev.profile)
assert(index >= 1 and index <= tonumber(profile.BssidNum), "mtwifi index invalid")
local function set_token(field, value, fallback)
  local values = {}
  for position = 1, tonumber(profile.BssidNum) do
    values[position] = token(profile[field], position, fallback)
  end
  values[index] = tostring(value)
  profile[field] = table.concat(values, ";")
end
local current_auth = token(profile.AuthMode, index, "OPEN")
local current_cipher = token(profile.EncrypType, index, "NONE")
if input.auth then
  if input.auth ~= current_auth or input.cipher ~= current_cipher then
    set_token("AuthMode", input.auth, "OPEN")
    set_token("EncrypType", input.cipher, "NONE")
    set_token("IEEE8021X", "0", "0")
    set_token("RekeyMethod", input.auth == "OPEN" and "DISABLE" or "TIME", "DISABLE")
    if input.auth ~= "OPEN" then
      set_token("DefaultKeyID", "2", "1")
      set_token("RekeyInterval", "3600", "3600")
    end
  end
else
  assert(input.encryption == "mtwifi:" .. current_auth .. "/" .. current_cipher
      or (input.encryption == "wpa2" and current_auth == "WPA2")
      or (input.encryption == "sae" and current_auth == "WPA3PSK")
      or (input.encryption == "sae-mixed" and current_auth == "WPA2PSKWPA3PSK")
      or (input.encryption == "owe" and current_auth == "OWE"), "unsupported mtwifi security")
end
profile["SSID" .. index] = input.ssid
if input.psk then profile["WPAPSK" .. index] = input.key end
set_token("HideSSID", input.hidden and "1" or "0", "0")
profile.Channel = input.channel
profile.AutoChannelSelect = input.channel == "0" and "3" or "0"
if input.width then
  local unchanged_width = (profile.HT_BW == "0" and input.width == "20")
      or (profile.HT_BW == "1" and (profile.VHT_BW or "0") == "0" and input.width == "40")
      or (profile.VHT_BW == "1" and input.width == "80")
      or (profile.VHT_BW == "2" and input.width == "160")
      or (profile.VHT_BW == "3" and input.width == "80+80")
  profile.HT_BW = input.width == "20" and "0" or "1"
  profile.VHT_BW = input.width == "80" and "1" or input.width == "160" and "2"
      or input.width == "80+80" and "3" or "0"
  if input.width == "40" and not unchanged_width then profile.HT_BSSCoexistence = "0" end
  if input.width ~= "80+80" then profile.VHT_Sec80_Channel = nil end
  if wifi.band(profile.WirelessMode) == "5G" and tonumber(input.channel) > 14 then
    local channel = tonumber(input.channel)
    profile.HT_EXTCHA = (channel % 8 == 4 or channel % 8 == 5) and "1" or "0"
  end
end
if input.country ~= "" then profile.CountryCode = input.country end
profile.TxPower = input.txpower
wifi.save_profile(profile, dev.profile)
local saved = load_profile(dev.profile)
for field, value in pairs(profile) do
  assert(tostring(saved[field]) == tostring(value), "mtwifi profile write failed")
end
local down = {}
for _, other in ipairs(dev.vifs or {}) do
  if other.vifname ~= input.ifname and other.state ~= "up" then
    down[#down + 1] = other.vifname
  end
end
run("/sbin/mtkwifi reload " .. quote(dev.devname))
for _, ifname in ipairs(down) do run("ifconfig " .. quote(ifname) .. " down") end
run("ifconfig " .. quote(vif.vifname) .. (input.disabled and " down" or " up"))
local backup = wifi.__profile_bak_path(dev.profile)
run("cp -f " .. quote(dev.profile) .. " " .. quote(backup))
emit({installed=true, ok=true})
''';

  Future<Map<String, dynamic>> _runMtwifiLua(
    String script, [
    Map<String, dynamic>? input,
  ]) async {
    final encoded = utf8.encode(jsonEncode(input ?? const {}));
    final literal = encoded
        .map((value) => '\\${value.toString().padLeft(3, '0')}')
        .join();
    final response = await call('file', 'exec', {
      'command': '/usr/bin/lua',
      'params': [
        '-e',
        '$_luaLibrary\nlocal input = json.parse("$literal")\n$script',
      ],
    });
    if ((asInt(response['code']) ?? -1) != 0) {
      throw const UbusException('mtwifi Lua execution failed');
    }
    final output = asStr(response['stdout']) ?? '';
    try {
      final result = asMap(jsonDecode(output));
      if (!result.containsKey('installed')) {
        throw const FormatException('Invalid mtwifi response');
      }
      return result;
    } on FormatException {
      throw const UbusException('Invalid mtwifi response');
    }
  }

  Future<List<WifiConfigItem>?> fetchMtwifiConfigs(
    List<RadioSummary> liveRadios,
  ) async {
    final response = await _runMtwifiLua(_readScript);
    if (!asBool(response['installed'])) return null;
    return parseMtwifiConfigs(response, liveRadios);
  }

  Future<List<Map<String, dynamic>>> fetchMtwifiRadioSummaries() async {
    final configs = await fetchMtwifiConfigs(const []);
    if (configs == null) return const [];
    final activeConfigs = configs.where(
      (item) => !item.disabled && (item.liveIfname?.isNotEmpty ?? false),
    );
    return Future.wait(activeConfigs.map((item) async {
      final ifname = item.liveIfname!;
      var clients = 0;
      try {
        final assoc = await call('iwinfo', 'assoclist', {'device': ifname});
        clients = asList(assoc['results']).length;
      } catch (_) {}
      return <String, dynamic>{
        'device': ifname,
        'ssid': item.ssid,
        'band': item.band,
        if (item.liveChannel != null || int.tryParse(item.channel) != null)
          'channel': item.liveChannel ?? int.tryParse(item.channel),
        'htmode': item.liveHtmode ?? item.htmode,
        'encryption': item.encryption,
        'clients': clients,
      };
    }));
  }

  Map<String, dynamic> _mtwifiTarget(String ifaceSection) {
    final parts = ifaceSection.split(':');
    if (parts.length != 3 ||
        parts.first != 'mtwifi' ||
        !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(parts[1]) ||
        !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(parts[2])) {
      throw const UbusException('Invalid mtwifi interface');
    }
    return {'device': parts[1], 'ifname': parts[2]};
  }

  Future<void> toggleMtwifiInterface(String ifaceSection, bool disabled) async {
    final response = await _runMtwifiLua(
      '$_findInterface\n'
      'run("ifconfig " .. quote(vif.vifname) .. '
      '(input.disabled and " down" or " up"))\n'
      'emit({installed=true, ok=true})',
      {..._mtwifiTarget(ifaceSection), 'disabled': disabled},
    );
    if (!asBool(response['ok'])) {
      throw const UbusException('mtwifi interface toggle failed');
    }
  }

  Future<void> saveMtwifiConfig({
    required String ifaceSection,
    required String deviceSection,
    required String ssid,
    required String key,
    required String encryption,
    required bool disabled,
    required bool hidden,
    required String channel,
    required String htmode,
    required String country,
    required String txpower,
  }) async {
    final target = _mtwifiTarget(ifaceSection);
    if (target['device'] != deviceSection ||
        ssid.isEmpty ||
        utf8.encode(ssid).length > 32 ||
        [ssid, key].any((value) => RegExp(r'[\r\n\x00]').hasMatch(value))) {
      throw const UbusException('Invalid mtwifi SSID or key');
    }
    final security = encryption.split('+').first;
    final auth = switch (security) {
      'none' => 'OPEN',
      'psk' => 'WPAPSK',
      'psk2' => 'WPA2PSK',
      'psk-mixed' => 'WPAPSKWPA2PSK',
      _ => null,
    };
    final psk = const {'psk', 'psk2', 'psk-mixed', 'sae', 'sae-mixed'}
        .contains(security);
    final keyBytes = utf8.encode(key).length;
    if (psk &&
        !(keyBytes >= 8 && keyBytes <= 63) &&
        !RegExp(r'^[A-Fa-f0-9]{64}$').hasMatch(key)) {
      throw const UbusException('Invalid mtwifi WPA key');
    }
    final cleanChannel = channel.trim();
    final channelNumber = cleanChannel.isEmpty || cleanChannel == 'auto'
        ? 0
        : int.tryParse(cleanChannel);
    final power = txpower.isEmpty || txpower == 'auto'
        ? 100
        : int.tryParse(txpower);
    final cleanCountry = country.trim().toUpperCase();
    final width = htmode.isEmpty
        ? null
        : RegExp(r'^(?:HT|VHT|HE)(20|40|80|160|80\+80)$')
            .firstMatch(htmode)?.group(1);
    if (channelNumber == null ||
        channelNumber < 0 ||
        channelNumber > 196 ||
        power == null || power < 1 || power > 100 ||
        (htmode.isNotEmpty && width == null) ||
        (cleanCountry.isNotEmpty &&
            !RegExp(r'^(?:[A-Z]{2}|00)$').hasMatch(cleanCountry))) {
      throw const UbusException('Invalid mtwifi radio settings');
    }
    final cipher = security == 'none'
        ? 'NONE'
        : encryption.endsWith('+tkip')
            ? 'TKIP'
            : encryption.endsWith('+tkip+ccmp')
                ? 'TKIPAES'
                : 'AES';
    final response = await _runMtwifiLua(
      '$_findInterface\n$_saveScript',
      {
        ...target,
        'ssid': ssid,
        'key': key,
        'encryption': encryption,
        if (auth != null) 'auth': auth,
        'cipher': cipher,
        'psk': psk,
        'disabled': disabled,
        'hidden': hidden,
        'channel': channelNumber.toString(),
        if (width != null) 'width': width,
        'country': cleanCountry,
        'txpower': power.toString(),
      },
    );
    if (!asBool(response['ok'])) {
      throw const UbusException('mtwifi configuration save failed');
    }
  }

  static List<WifiConfigItem> parseMtwifiConfigs(
    Map<String, dynamic> response,
    List<RadioSummary> liveRadios,
  ) {
    String token(dynamic value, int index, String fallback) {
      final parts = (asStr(value) ?? '').split(';');
      return index <= parts.length && parts[index - 1].isNotEmpty
          ? parts[index - 1]
          : fallback;
    }

    final items = <WifiConfigItem>[];
    for (final raw in asList(response['devices'])) {
      final dev = asMap(raw);
      final name = asStr(dev['devname']) ?? '';
      final config = asMap(dev['config']);
      final mode = asInt(token(config['WirelessMode'], 1, '0')) ?? 0;
      final band = const {0, 1, 4, 6, 7, 9, 16}.contains(mode)
          ? '2.4 GHz'
          : '5 GHz';
      final width = !asBool(config['HT_BW']) ? '20' : switch (asInt(config['VHT_BW']) ?? 0) {
        1 => '80',
        2 => '160',
        3 => '80+80',
        _ => asBool(config['HT_BW']) ? '40' : '20',
      };
      final htmode = '${mode == 16 || mode == 17 ? 'HE' : const {14, 15}.contains(mode) ? 'VHT' : 'HT'}$width';
      for (final entry in asList(dev['vifs'])) {
        final vif = asMap(entry);
        final ifname = asStr(vif['vifname']) ?? '';
        final index = asInt(vif['vifidx']) ?? 0;
        if (name.isEmpty || ifname.isEmpty || index < 1) continue;
        final auth = token(config['AuthMode'], index, 'OPEN').toUpperCase();
        final cipher = token(config['EncrypType'], index, 'NONE').toUpperCase();
        var encryption = switch (auth) {
          'OPEN' when cipher == 'NONE' => 'none',
          'WPAPSK' => 'psk',
          'WPA2PSK' => 'psk2',
          'WPAPSKWPA2PSK' => 'psk-mixed',
          'WPA3PSK' => 'sae',
          'WPA2PSKWPA3PSK' => 'sae-mixed',
          'OWE' => 'owe',
          'WPA2' => 'wpa2',
          _ => 'mtwifi:$auth/$cipher',
        };
        if (const {'psk', 'psk2', 'psk-mixed'}.contains(encryption)) {
          encryption = switch (cipher) {
            'TKIP' => '$encryption+tkip',
            'TKIPAES' => '$encryption+tkip+ccmp',
            'AES' => encryption,
            _ => 'mtwifi:$auth/$cipher',
          };
        }
        final channel = token(config['Channel'], 1, '0');
        final draft = WifiConfigItem(
          backend: WifiConfigBackend.mtwifi,
          ifaceSection: 'mtwifi:$name:$ifname',
          deviceSection: name,
          ssid: asRawStr(config['SSID$index']) ?? ifname,
          key: asRawStr(config['WPAPSK$index']) ?? '',
          encryption: encryption,
          disabled: asStr(vif['state']) != 'up',
          hidden: token(config['HideSSID'], index, '0') == '1',
          band: band,
          channel: channel == '0' ? 'auto' : channel,
          htmode: htmode,
          country: asStr(config['CountryCode']) ?? '',
          txpower: asStr(config['TxPower']) ?? '',
          liveIfname: ifname,
        );
        final radio = draft.disabled
            ? null
            : UbusClient.matchRadioForWifi(draft, liveRadios);
        items.add(draft.copyWithLive(
          liveClients: radio?.clients,
          liveChannel: radio?.channel,
          liveHtmode: radio?.htmode,
          band: radio?.band,
        ));
      }
    }
    items.sort((left, right) {
      if (left.is5g != right.is5g) return left.is5g ? -1 : 1;
      return left.ssid.compareTo(right.ssid);
    });
    return items;
  }
}