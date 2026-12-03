'use strict';
'require view';
'require form';
'require uci';
'require fs';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('guest_watch'),
			fs.read('/tmp/dhcp.leases').catch(function() { return ''; })
		]);
	},

	render: function(data) {
		var leasesRaw = data[1] || '';
		var leases = [];

		// /tmp/dhcp.leases をパースして候補リストを作成
		leasesRaw.trim().split('\n').forEach(function(line) {
			if (!line) return;
			var parts = line.split(/\s+/);
			if (parts.length >= 4) {
				var mac = parts[1].toLowerCase();
				var ip = parts[2];
				var host = (parts[3] && parts[3] !== '*') ? parts[3] : '不明';
				leases.push({ mac: mac, ip: ip, host: host });
			}
		});

		var m, s, o;

		m = new form.Map('guest_watch', _('Guest Watch - 来客端末 入退室通知'),
			_('Wi-Fi端末の接続・切断を検知し、登録された連絡先へメールで入退室を通知します。メール送信には /etc/msmtprc の事前設定が必要です。'));

		// =========================================================
		// セクション1: グローバル設定（タブ分け）
		// =========================================================
		s = m.section(form.NamedSection, 'global', 'settings', _('基本設定'));
		s.anonymous = true;
		s.addremove = false;

		s.tab('general', _('基本・判定設定'));
		s.tab('templates', _('メール文面テンプレート'));

		// --- タブ1: 基本・判定設定 ---
		o = s.taboption('general', form.Flag, 'enabled', _('システムを有効にする'),
			_('オフにするとすべての検知・通知処理を一時停止します。'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'admin_email', _('管理者メールアドレス (admin_email)'),
			_('保護者宛てメールのBcc控え、および未登録端末検知時の通知先になります。'));
		o.placeholder = 'admin@example.com';

		o = s.taboption('general', form.Flag, 'unknown_notify', _('未登録端末の接続を通知する'),
			_('DHCPプール（.100〜.199）にリスト未登録の端末が接続した際、管理者へ通知します。'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'lan_iface', _('LANインターフェース名'));
		o.default = 'br-lan';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'enter_threshold', _('入室確定の連続確認回数'),
			_('接続検知後、この回数連続で生存確認が取れたら入室と判定します（1回＝約1分）。'));
		o.datatype = 'uinteger';
		o.default = '3';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'exit_threshold', _('退室確定の連続無応答回数'),
			_('この回数連続でarpingに応答がない場合、退室と判定します（1回＝約1分）。'));
		o.datatype = 'uinteger';
		o.default = '3';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'cooldown_sec', _('再入室クールタイム（秒）'),
			_('退室通知後、この秒数が経過するまで再入室判定をスキップします（900秒＝15分）。'));
		o.datatype = 'uinteger';
		o.default = '900';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'unknown_cooldown_sec', _('未登録端末の再通知抑止時間（秒）'),
			_('同一の未登録MACアドレスに対する再通知を抑止する秒数（3600秒＝60分）。'));
		o.datatype = 'uinteger';
		o.default = '3600';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'arping_count', _('arping 最大送信回数'));
		o.datatype = 'uinteger';
		o.default = '11';
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'arping_wait', _('arping 最大待機秒数'));
		o.datatype = 'uinteger';
		o.default = '10';
		o.rmempty = false;

		// --- タブ2: メール文面テンプレート ---
		o = s.taboption('templates', form.Value, 'subject_enter', _('入室メール件名'),
			_('使用可能な変数: {NAME}, {TIME}'));
		o.default = '【入室通知】{NAME}が遊びに来ました';

		o = s.taboption('templates', form.Value, 'body_enter', _('入室メール本文'),
			_('改行は \\n と記述してください。使用可能な変数: {NAME}, {TIME}'));
		o.default = '{NAME}のスマートフォンが自宅Wi-Fiに接続しました。\\n時刻: {TIME}';

		o = s.taboption('templates', form.Value, 'subject_exit', _('退室メール件名'),
			_('使用可能な変数: {NAME}, {TIME}'));
		o.default = '【退室通知】{NAME}が帰りました';

		o = s.taboption('templates', form.Value, 'body_exit', _('退室メール本文'),
			_('改行は \\n と記述してください。使用可能な変数: {NAME}, {TIME}'));
		o.default = '{NAME}のスマートフォンが自宅Wi-Fiから切断されました。\\n時刻: {TIME}';

		o = s.taboption('templates', form.Value, 'subject_unknown', _('未登録端末メール件名'),
			_('使用可能な変数: {IP}, {MAC}, {HOST}, {TIME}'));
		o.default = '【Wi-Fi検知】未登録の端末が接続しました';

		o = s.taboption('templates', form.Value, 'body_unknown', _('未登録端末メール本文'),
			_('改行は \\n と記述してください。使用可能な変数: {IP}, {MAC}, {HOST}, {TIME}'));
		o.default = 'リスト未登録の端末が自宅Wi-Fiに接続しました。\\nIPアドレス: {IP}\\nMACアドレス: {MAC}\\nホスト名: {HOST}\\n時刻: {TIME}';

		// =========================================================
		// セクション2: 監視対象端末リスト（テーブル形式）
		// =========================================================
		s = m.section(form.GridSection, 'guest', _('監視対象端末リスト'),
			_('通知対象とする端末のMACアドレス・呼び名・通知先メールアドレスを登録します。'));
		s.anonymous = true;
		s.addremove = true;
		s.sortable = true;

		o = s.option(form.Flag, 'enabled', _('有効'));
		o.default = '1';
		o.rmempty = false;
		o.editable = true;

		o = s.option(form.Value, 'mac', _('MACアドレス'));
		o.datatype = 'macaddr';
		o.rmempty = false;
		o.placeholder = 'aa:bb:cc:dd:ee:ff';
		// 現在DHCPリース中の端末をドロップダウン候補に追加
		leases.forEach(function(item) {
			o.value(item.mac, item.mac + ' (' + item.ip + ' / ' + item.host + ')');
		});

		o = s.option(form.Value, 'name', _('呼び名'));
		o.rmempty = false;
		o.placeholder = '〇〇ちゃん';

		o = s.option(form.Value, 'email', _('通知先メールアドレス'));
		o.rmempty = false;
		o.placeholder = 'parent@example.com';

		return m.render();
	}
});
