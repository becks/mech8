// Gocce: the engine of pioggia.
//
// Hits: one short voice each, freeing itself. A rain bed under them (hiss and a patter
// of tiny clicks, as dense as the rain). Everything goes through a ping-pong echo and
// a GVerb hall, then a limiter.
//
// hit hz amp pan kind     kind 0 = a drop (the timbre), 1 = a splash (the splash timbre, shorter)
// thunder amp             a low rumble of a few seconds
// timbre i / splash i     0 plink (a bubble: its pitch rises as it closes, with the tick of the impact),
//                         1 wood (marimba bar), 2 kalimba (plucked), 3 glass (inharmonic, bell-like)
// decay f (s), bright f (0-1)
// bed f (0-1) the rain bed's level, rain f (drops a second) its density
// mix f, room f, damp f (0-1)       the hall
// echo f (0-1), echotime f (s), echofb f (0-0.9)
// amp f                             master

Engine_Gocce : CroneEngine {
	var voices, bus, verb, bed, names;
	var timbre, splash, decay, bright;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		names = [\gocce_plink, \gocce_wood, \gocce_pluck, \gocce_glass];
		timbre = 0; splash = 0; decay = 0.8; bright = 0.5;

		// a drop into water: the bubble it traps rings, rising in pitch as it shrinks
		// (Minnaert), after the short noisy tick of the impact
		SynthDef(\gocce_plink, { arg out, hz = 440, amp = 0.3, pan = 0, decay = 0.8, bright = 0.5;
			var f = hz * Rand(0.994, 1.006)
				* (0.72 + (0.28 * EnvGen.ar(Env([0, 1], [0.03 + (decay * 0.15)], -4))));
			var env = EnvGen.ar(Env.perc(0.0005, decay * 0.45, 1, -5), doneAction: 2);
			var body = SinOsc.ar(f) + SinOsc.ar(f * 2, 0, 0.1 * bright);
			var tick = HPF.ar(WhiteNoise.ar(1), 2500) * EnvGen.ar(Env.perc(0, 0.004)) * (0.1 + (0.3 * bright));
			Out.ar(out, Pan2.ar(((body * env) + tick) * amp, pan));
		}).add;

		// a wooden bar: three modes of a marimba, a soft mallet
		SynthDef(\gocce_wood, { arg out, hz = 440, amp = 0.3, pan = 0, decay = 0.8, bright = 0.5;
			var exc = LPF.ar(Impulse.ar(0) + (WhiteNoise.ar(0.3) * EnvGen.ar(Env.perc(0, 0.002))), 2000 + (bright * 8000));
			var sig = DynKlank.ar(`[[1, 3.99 * Rand(0.995, 1.005), 10.65], [1, 0.05 + (0.3 * bright), 0.1 * bright], [1, 0.3, 0.1]],
				exc, hz * Rand(0.996, 1.004), 0, decay * 1.5);
			var life = EnvGen.ar(Env.linen(0, (decay * 3) + 0.2, 0.05), doneAction: 2);
			Out.ar(out, Pan2.ar(sig * life * amp, pan));
		}).add;

		// kalimba: a plucked tine (Karplus-Strong) with a sine under it
		SynthDef(\gocce_pluck, { arg out, hz = 440, amp = 0.3, pan = 0, decay = 0.8, bright = 0.5;
			var sig = Pluck.ar(WhiteNoise.ar(0.5), Impulse.kr(0), 0.05, (hz * Rand(0.997, 1.003)).reciprocal,
				decay * 3, 0.6 - (bright * 0.5));
			var life = EnvGen.ar(Env.linen(0, (decay * 4) + 0.2, 0.05), doneAction: 2);
			sig = sig + (SinOsc.ar(hz) * EnvGen.ar(Env.perc(0.002, decay)) * 0.3);
			sig = LeakDC.ar(sig);
			Out.ar(out, Pan2.ar(sig * life * amp, pan));
		}).add;

		// glass: inharmonic modes, a drop on a window or a glass bowl
		SynthDef(\gocce_glass, { arg out, hz = 440, amp = 0.3, pan = 0, decay = 0.8, bright = 0.5;
			var exc = Impulse.ar(0) * 0.5;
			var sig = DynKlank.ar(`[[1, 2.32, 4.25, 6.63, 9.38],
				[1, 0.5, 0.3 * bright, 0.2 * bright, 0.12 * bright],
				[1.2, 0.8, 0.45, 0.3, 0.2]], exc, hz * Rand(0.997, 1.003), 0, decay * 2);
			var life = EnvGen.ar(Env.linen(0, (decay * 4) + 0.2, 0.05), doneAction: 2);
			Out.ar(out, Pan2.ar(sig * life * amp * 0.7, pan));
		}).add;

		// thunder: brown noise, low-passed and wandering, a few seconds long
		SynthDef(\gocce_tuono, { arg out, amp = 0.5;
			var env = EnvGen.ar(Env.new([0, 1, 0.4, 0], [0.05, 0.8, 3.5], [2, -2, -4]), doneAction: 2);
			var sig = LPF.ar(BrownNoise.ar(1 ! 2), 120 + LFNoise1.kr(6).range(0, 300));
			Out.ar(out, sig * env * amp * 2);
		}).add;

		// the rain itself under the drops: a hiss and a patter of tiny clicks,
		// both as dense as the rain
		SynthDef(\gocce_bed, { arg out, amp = 0, rain = 4, bright = 0.5;
			var d = rain.lag(1.5);
			var dens = (d / 20).clip(0, 1.5);
			var hiss = PinkNoise.ar(1 ! 2);
			var patter = Decay2.ar(Dust.ar((10 + (d * 30)) ! 2), 0.0003, 0.003) * WhiteNoise.ar(1 ! 2);
			var sig;
			hiss = (BPF.ar(hiss, 1800 + (bright * 3000), 1.2) * 0.5) + (LPF.ar(hiss, 350) * 0.3);
			patter = BHiPass.ar(patter, 1200 + (bright * 2000));
			sig = (hiss * 0.12 * dens.sqrt) + (patter * 0.25 * dens.sqrt.clip(0.2, 1.2));
			sig = sig * (LFNoise2.kr(0.2 ! 2).range(0.75, 1.0));
			Out.ar(out, sig * amp.lag(0.5));
		}).add;

		SynthDef(\gocce_verb, { arg in, out, mix = 0.3, room = 0.7, damp = 0.5, amp = 1,
			echo = 0, echotime = 0.375, echofb = 0.45;
			var dry = In.ar(in, 2);
			var mono = (dry[0] + dry[1]) * 0.5;
			var fb = LocalIn.ar(2);
			// ping-pong: in on the left, each repeat crosses to the other side, darker each time
			var e = DelayC.ar([mono, 0] + (fb.reverse * echofb.clip(0, 0.9)), 2.0, echotime.lag(0.5).clip(0.02, 2.0));
			var wet, sig;
			LocalOut.ar(HPF.ar(LPF.ar(e, 3200), 150));
			wet = GVerb.ar(HPF.ar(mono + ((e[0] + e[1]) * 0.5 * echo), 180), 60,
				1 + (room * 7), damp, 0.5, 20, 0, 0.5, 0.6, 61);
			sig = (dry * (1 - (mix * 0.5))) + (e * echo) + (wet * mix * 1.2);
			Out.ar(out, Limiter.ar(LeakDC.ar(sig * amp), 0.95));
		}).add;

		context.server.sync;

		bus = Bus.audio(context.server, 2);
		voices = Group.head(context.xg);
		bed = Synth.head(context.xg, \gocce_bed, [\out, bus]);
		verb = Synth.after(voices, \gocce_verb, [\in, bus, \out, context.out_b]);

		this.addCommand("hit", "fffi", { arg msg;
			var isSplash = msg[4] == 1;
			var which = if(isSplash, { splash }, { timbre });
			Synth(names[which.clip(0, 3)], [
				\out, bus, \hz, msg[1], \amp, msg[2], \pan, msg[3],
				\decay, if(isSplash, { decay * 0.5 }, { decay }), \bright, bright
			], voices);
		});
		this.addCommand("thunder", "f", { arg msg;
			Synth(\gocce_tuono, [\out, bus, \amp, msg[1]], voices);
		});
		this.addCommand("timbre", "i", { arg msg; timbre = msg[1]; });
		this.addCommand("splash", "i", { arg msg; splash = msg[1]; });
		this.addCommand("decay", "f", { arg msg; decay = msg[1]; });
		this.addCommand("bright", "f", { arg msg; bright = msg[1]; bed.set(\bright, msg[1]); });
		this.addCommand("bed", "f", { arg msg; bed.set(\amp, msg[1]); });
		this.addCommand("rain", "f", { arg msg; bed.set(\rain, msg[1]); });
		this.addCommand("mix", "f", { arg msg; verb.set(\mix, msg[1]); });
		this.addCommand("room", "f", { arg msg; verb.set(\room, msg[1]); });
		this.addCommand("damp", "f", { arg msg; verb.set(\damp, msg[1]); });
		this.addCommand("echo", "f", { arg msg; verb.set(\echo, msg[1]); });
		this.addCommand("echotime", "f", { arg msg; verb.set(\echotime, msg[1]); });
		this.addCommand("echofb", "f", { arg msg; verb.set(\echofb, msg[1]); });
		this.addCommand("amp", "f", { arg msg; verb.set(\amp, msg[1]); });
	}

	free {
		voices.free;
		bed.free;
		verb.free;
		bus.free;
	}
}
