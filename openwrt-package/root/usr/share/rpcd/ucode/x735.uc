#!/usr/bin/env ucode
// luci.x735 ubus backend for luci-app-x735
// Exposes get_status: current temperature, PWM state, service states.
// The shutdown pin level is read from /var/run/x735-pwr.state which the
// xPWR.sh daemon refreshes on every poll (calling rpcd's own ubus "file"
// object from here would deadlock rpcd).

'use strict';

import { readfile, lsdir } from 'fs';
import { cursor } from 'uci';

function read_num(path) {
	let v = readfile(path);

	return (v == null) ? null : int(trim(v));
}

function proc_running(needle) {
	for (let pid in lsdir('/proc')) {
		if (!match(pid, /^[0-9]+$/))
			continue;

		let cmd = readfile(`/proc/${pid}/cmdline`);

		if (cmd != null && index(cmd, needle) >= 0)
			return true;
	}

	return false;
}

function gpio_state(chip, pin) {
	return read_num('/var/run/x735-pwr.state');
}

const methods = {
	get_status: {
		call: function() {
			let uci = cursor();
			let g = uci.get_all('x735', 'global') ?? {};
			let f = uci.get_all('x735', 'fan') ?? {};
			let p = uci.get_all('x735', 'power') ?? {};

			let chip = f.pwmchip ?? 'pwmchip0';
			let channel = int(f.channel ?? 1);

			let pwm = {
				chip: chip,
				channel: channel,
				present: false,
				period: null,
				duty_cycle: null,
				duty_pct: null,
				enabled: null
			};

			let base = `/sys/class/pwm/${chip}/pwm${channel}`;
			pwm.period = read_num(`${base}/period`);
			pwm.duty_cycle = read_num(`${base}/duty_cycle`);
			pwm.enabled = read_num(`${base}/enable`);
			pwm.present = (pwm.period != null);

			if (pwm.period > 0 && pwm.duty_cycle != null)
				pwm.duty_pct = int(pwm.duty_cycle * 100 / pwm.period + 0.5);

			let shutdown_pin = int(p.shutdown_pin ?? 5);

			return {
				board: g.board ?? 'v2.5',
				gpiochip: g.gpiochip ?? 'gpiochip0',
				temp: (read_num('/sys/class/thermal/thermal_zone0/temp') ?? -1000) / 1000.0,
				pwm: pwm,
				services: {
					fan: proc_running('/etc/x735/x735-fan.sh'),
					power: proc_running('/etc/x735/xPWR.sh')
				},
				gpio: {
					shutdown_pin: shutdown_pin,
					state: gpio_state(g.gpiochip ?? 'gpiochip0', shutdown_pin)
				}
			};
		}
	}
};

return { 'luci.x735': methods };
