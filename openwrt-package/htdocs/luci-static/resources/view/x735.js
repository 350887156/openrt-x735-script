'use strict';
'require view';
'require form';
'require rpc';
'require poll';
'require fs';
'require ui';

var callX735Status = rpc.declare({
	object: 'luci.x735',
	method: 'get_status',
	expect: {}
});

var PIN_PRESETS = {
	'v1.0': { shutdown_pin: '4', boot_pin: '17', button_pin: '18' },
	'v2.1': { shutdown_pin: '5', boot_pin: '12', button_pin: '20' },
	'v2.5': { shutdown_pin: '5', boot_pin: '12', button_pin: '20' },
	'v3.0': { shutdown_pin: '5', boot_pin: '12', button_pin: '20' }
};

function isNum(value) {
	return /^[0-9]+$/.test(value);
}

return view.extend({
	load: function() {
		return callX735Status().catch(function() { return null; });
	},

	render: function(status) {
		var self = this;

		/* ---- status header ---- */

		var elTemp = E('span', {}, [ status && status.temp >= 0 ? '%.1f\u202f°C'.format(status.temp) : '-' ]);
		var elDuty = E('span', {}, [ status && status.pwm && status.pwm.duty_pct != null ? '%d%%'.format(status.pwm.duty_pct) : '-' ]);
		var elChip = E('span', {}, [ status && status.pwm ? '%s/%d (%s)'.format(status.pwm.chip, status.pwm.channel, status.pwm.present ? _('exported') : _('not exported')) : '-' ]);
		var elFreq = E('span', {}, [ status && status.pwm && status.pwm.period > 0 ? '%.1f kHz'.format(1000000000 / status.pwm.period / 1000) : '-' ]);
		var elFan = E('span', {}, [ status && status.services && status.services.fan ? _('Running') : _('Stopped') ]);
		var elPwr = E('span', {}, [ status && status.services && status.services.power ? _('Running') : _('Stopped') ]);
		var elGpio = E('span', {}, [ status && status.gpio && status.gpio.state != null ? '%d (GPIO%d)'.format(status.gpio.state, status.gpio.shutdown_pin) : '-' ]);

		var row = function(label, valueEl) {
			return E('div', { 'class': 'tr' }, [
				E('div', { 'class': 'td left', 'width': '35%' }, [ label ]),
				E('div', { 'class': 'td left' }, [ valueEl ])
			]);
		};

		var statusNode = E('div', { 'class': 'table' }, [
			row(_('CPU temperature'), elTemp),
			row(_('Fan duty cycle'), elDuty),
			row(_('PWM chip / channel'), elChip),
			row(_('PWM frequency'), elFreq),
			row(_('Fan control service'), elFan),
			row(_('Power button daemon'), elPwr),
			row(_('Shutdown pin level'), elGpio)
		]);

		poll.add(L.bind(function() {
			return callX735Status().then(function(st) {
				if (!st)
					return;

				if (st.temp >= 0)
					elTemp.textContent = '%.1f\u202f°C'.format(st.temp);

				if (st.pwm && st.pwm.duty_pct != null)
					elDuty.textContent = '%d%%'.format(st.pwm.duty_pct);

				if (st.pwm)
					elChip.textContent = '%s/%d (%s)'.format(st.pwm.chip, st.pwm.channel, st.pwm.present ? _('exported') : _('not exported'));

				if (st.pwm && st.pwm.period > 0)
					elFreq.textContent = '%.1f kHz'.format(1000000000 / st.pwm.period / 1000);

				elFan.textContent = (st.services && st.services.fan) ? _('Running') : _('Stopped');
				elPwr.textContent = (st.services && st.services.power) ? _('Running') : _('Stopped');

				if (st.gpio && st.gpio.state != null)
					elGpio.textContent = '%d (GPIO%d)'.format(st.gpio.state, st.gpio.shutdown_pin);
			}).catch(function() {});
		}, self), 5);

		var restartBtn = E('button', {
			'class': 'btn cbi-button cbi-button-apply',
			'click': ui.createHandlerFn(self, function() {
				return fs.exec_direct('/etc/init.d/x735', [ 'restart' ])
					.then(function() {
						ui.addNotification(null, E('p', _('Services restarted')), 'info');
					})
					.catch(function(e) {
						ui.addNotification(null, E('p', _('Restart failed: %s').format(e.message ? e.message : e)), 'error');
					});
			})
		}, [ _('Restart services') ]);

		/* ---- configuration form ---- */

		var m = new form.Map('x735', _('X735 Power & Fan'),
			_('Geekworm X735 safe shutdown, power button daemon and temperature controlled PWM fan.'));

		var s, o;

		s = m.section(form.TypedSection, 'global', _('Board'));
		s.anonymous = true;

		o = s.option(form.ListValue, 'board', _('X735 board version'),
			_('Choosing a version fills in the default pins below. V1.0 has no PWM fan header.'));
		o.value('v1.0', _('X735 V1.0 (no PWM fan)'));
		o.value('v2.1', 'X735 V2.1');
		o.value('v2.5', 'X735 V2.5');
		o.value('v3.0', 'X735 V3.0');
		o.onchange = function(ev, section_id, value) {
			var preset = PIN_PRESETS[value];

			if (!preset)
				return;

			for (var key in preset) {
				var sec = (key == 'button_pin') ? 'softoff' : 'power';
				var opt = this.map.lookupOption(key, sec);

				if (opt) {
					try { opt.getUIElement(sec).setValue(preset[key]); } catch (e) {}
				}
			}
		};

		o = s.option(form.Value, 'gpiochip', _('GPIO chip'),
			_('Chip name from "gpiodetect"; gpiochip0 on all current Raspberry Pi models.'));
		o.placeholder = 'gpiochip0';
		o.rmempty = false;

		s = m.section(form.TypedSection, 'power', _('Power button daemon'),
			_('Watches the on-board button: short press reboots, longer press turns the board off.'));
		s.anonymous = true;

		o = s.option(form.Flag, 'enabled', _('Enabled'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'shutdown_pin', _('Shutdown signal pin (BCM)'),
			_('GPIO5 on V2.1/V2.5/V3.0, GPIO4 on V1.0.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.Value, 'boot_pin', _('Boot signal pin (BCM)'),
			_('GPIO12 on V2.1/V2.5/V3.0, GPIO17 on V1.0.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.Value, 'reboot_ms', _('Reboot pulse threshold (ms)'),
			_('Button held longer than this (but shorter than the poweroff threshold) triggers a reboot.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.Value, 'poweroff_ms', _('Poweroff pulse threshold (ms)'),
			_('Button held longer than this triggers a safe shutdown.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		s = m.section(form.TypedSection, 'softoff', _('Software shutdown'),
			_('Settings used by the "x735off" command line tool.'));
		s.anonymous = true;

		o = s.option(form.Value, 'button_pin', _('Soft-off button pin (BCM)'),
			_('GPIO20 on V2.1/V2.5/V3.0, GPIO18 on V1.0.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.Value, 'hold_s', _('Hold time (seconds)'),
			_('How long the soft-off pin is held high.'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		s = m.section(form.TypedSection, 'fan', _('Fan control'),
			_('Requires "dtoverlay=pwm-2chan,pin2=13,func2=4" in /boot/config.txt (pwmchip2 on Raspberry Pi 5).'));
		s.anonymous = true;

		o = s.option(form.Flag, 'enabled', _('Enabled'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Value, 'pwmchip', _('PWM chip'),
			_('pwmchip0 on Pi 0-4, pwmchip2 on Pi 5.'));
		o.rmempty = false;

		o = s.option(form.ListValue, 'channel', _('PWM channel'));
		o.value('0', 'PWM0');
		o.value('1', 'PWM1');
		o.default = '1';

		o = s.option(form.Value, 'freq', _('PWM frequency (Hz)'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.Value, 'interval', _('Polling interval (seconds)'));
		o.validate = function(section_id, value) { return isNum(value) ? true : _('Must be a number'); };

		o = s.option(form.DynamicList, 'bands', _('Fan curve (temperature = duty)'),
			_('The highest matching band wins; below the lowest band the fan stops. Example: 60=70'));
		o.placeholder = '60=70';
		o.validate = function(section_id, value) {
			if (value == null || value == '')
				return true;

			var m = /^([0-9]{1,3})=([0-9]{1,3})$/.exec(value);

			if (!m)
				return _('Format: temperature=duty, e.g. 60=70');

			if (+m[2] > 100)
				return _('Duty must be 0-100');

			return true;
		};

		/* ---- assemble page ---- */

		var node = E('div', {}, [
			E('h2', {}, [ _('X735 Power & Fan') ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				_('Geekworm X735 safe shutdown, power button daemon and temperature controlled PWM fan.')
			]),
			E('fieldset', { 'class': 'cbi-section' }, [
				E('legend', {}, [ _('Status') ]),
				statusNode,
				E('div', { 'class': 'cbi-page-actions', 'style': 'text-align:left' }, [ restartBtn ])
			])
		]);

		return m.render().then(function(formNode) {
			node.appendChild(formNode);
			return node;
		});
	},

	handleSaveApply: function(ev, mode) {
		var self = this;

		return Promise.resolve(
			this.super('handleSaveApply', [ ev, mode ])
		).catch(function(e) {
			ui.addNotification(null, E('p', _('Save failed: %s').format(e.message ? e.message : e)), 'error');
		}).then(function() {
			return fs.exec_direct('/etc/init.d/x735', [ 'restart' ]).then(function() {
				ui.addNotification(null, E('p', _('Configuration applied, services restarted')), 'info');
			}).catch(function(e) {
				ui.addNotification(null, E('p', _('Service restart failed: %s').format(e.message ? e.message : e)), 'error');
			});
		});
	}
});
