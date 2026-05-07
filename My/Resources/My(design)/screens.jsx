// screens.jsx — All screens for "My" app
// Uses iOS frame conventions but with our own brand palette and chrome

// Single source of truth — gets mutated by setTheme(hue) below.
// Components read these as live getters so a theme switch re-themes everything.
const BRAND = {
  primary: 'oklch(0.68 0.13 25)',
  primarySoft: 'oklch(0.95 0.035 25)',
  primaryDeep: 'oklch(0.52 0.15 25)',
  ink: '#0A0A0B',
  ink2: '#3C3C43',
  ink3: 'rgba(60,60,67,0.6)',
  ink4: 'rgba(60,60,67,0.3)',
  hairline: 'rgba(60,60,67,0.18)',
  bg: '#F2F2F7',
  card: '#FFFFFF',
  // dynamic, hue-derived (filled in by applyTheme below)
  warmBg: '#FFF8F5',
  orbGrad: '',
  orbShadow: '',
  ctaShadow: '',
  lockGrad: '',
  homeGrad: '',
};

// Apply a theme hue (0-360) and update BRAND in-place.
function applyTheme(hue) {
  const h = hue;
  BRAND.primary     = `oklch(0.68 0.13 ${h})`;
  BRAND.primarySoft = `oklch(0.95 0.035 ${h})`;
  BRAND.primaryDeep = `oklch(0.52 0.15 ${h})`;
  // warm-tinted page bg — slightly toward primary hue
  BRAND.warmBg      = `oklch(0.985 0.012 ${h})`;
  // orb / hero gradient: light-mid-deep along the hue
  BRAND.orbGrad     = `radial-gradient(circle at 35% 30%, oklch(0.92 0.06 ${h}) 0%, oklch(0.72 0.14 ${h}) 45%, oklch(0.55 0.15 ${h}) 90%)`;
  BRAND.orbShadow   = `oklch(0.55 0.15 ${h} / 0.45)`;
  BRAND.ctaShadow   = `oklch(0.55 0.15 ${h} / 0.45)`;
  BRAND.lockGrad    = `linear-gradient(180deg, oklch(0.22 0.04 ${h}) 0%, oklch(0.14 0.025 ${h}) 50%, oklch(0.28 0.045 ${h}) 100%)`;
  BRAND.homeGrad    = `linear-gradient(180deg, oklch(0.92 0.06 ${h}) 0%, oklch(0.72 0.14 ${h}) 60%, oklch(0.55 0.15 ${h}) 100%)`;
}

// ─────────────────────────────────────────────────────────────
// Brand wordmark — lowercase "my" with soft characterful look
// ─────────────────────────────────────────────────────────────
function MyWordmark({ size = 32, color = BRAND.primary }) {
  return (
    <span style={{
      fontFamily: '"Instrument Serif", "Times New Roman", serif',
      fontSize: size, fontStyle: 'italic', fontWeight: 400,
      color, letterSpacing: -0.5, lineHeight: 1,
    }}>my.</span>
  );
}

// ─────────────────────────────────────────────────────────────
// Avatar mark variations — abstract, impersonal forms
// ─────────────────────────────────────────────────────────────
function AvatarMark({ variant = 'orb', size = 88, hue = 25 }) {
  const s = size;
  const baseShadow = `0 16px 32px -8px oklch(0.55 0.15 ${hue} / 0.4)`;

  if (variant === 'orb') {
    return (
      <div style={{
        width: s, height: s, borderRadius: '50%',
        background: `radial-gradient(circle at 35% 30%, oklch(0.92 0.06 ${hue}) 0%, oklch(0.72 0.14 ${hue}) 45%, oklch(0.55 0.15 ${hue}) 90%)`,
        boxShadow: `${baseShadow}, inset -6px -8px 16px rgba(0,0,0,0.15), inset 4px 6px 14px rgba(255,255,255,0.5)`,
        animation: 'breathe 4s ease-in-out infinite',
      }} />
    );
  }

  if (variant === 'ring') {
    // simple thin ring — most "circumference" of the lot
    return (
      <svg width={s} height={s} viewBox="0 0 100 100" style={{ animation: 'breathe 4s ease-in-out infinite', filter: `drop-shadow(0 8px 16px oklch(0.55 0.15 ${hue} / 0.3))` }}>
        <circle cx="50" cy="50" r="44" fill="none"
          stroke={`oklch(0.6 0.14 ${hue})`} strokeWidth="2.5" />
      </svg>
    );
  }

  if (variant === 'rings') {
    // concentric rings — a quiet system
    return (
      <svg width={s} height={s} viewBox="0 0 100 100" style={{ animation: 'breathe 4s ease-in-out infinite' }}>
        <circle cx="50" cy="50" r="46" fill="none" stroke={`oklch(0.75 0.08 ${hue})`} strokeWidth="1" opacity="0.5"/>
        <circle cx="50" cy="50" r="34" fill="none" stroke={`oklch(0.65 0.12 ${hue})`} strokeWidth="1.2" opacity="0.7"/>
        <circle cx="50" cy="50" r="20" fill={`oklch(0.62 0.14 ${hue})`} />
      </svg>
    );
  }

  if (variant === 'aperture') {
    // ring + offset inner dot — feels like an iris / aperture
    return (
      <svg width={s} height={s} viewBox="0 0 100 100" style={{ animation: 'breathe 4s ease-in-out infinite', filter: `drop-shadow(0 8px 16px oklch(0.55 0.15 ${hue} / 0.3))` }}>
        <circle cx="50" cy="50" r="44" fill="none" stroke={`oklch(0.6 0.13 ${hue})`} strokeWidth="2"/>
        <circle cx="58" cy="42" r="14" fill={`oklch(0.62 0.15 ${hue})`} />
      </svg>
    );
  }

  if (variant === 'lens') {
    // soft gradient lens — flatter, more clinical
    return (
      <div style={{
        width: s, height: s, borderRadius: '50%',
        background: `conic-gradient(from 220deg, oklch(0.78 0.1 ${hue}), oklch(0.55 0.15 ${hue}), oklch(0.78 0.1 ${hue}))`,
        boxShadow: `${baseShadow}, inset 0 0 0 1px oklch(0.5 0.1 ${hue} / 0.3)`,
        animation: 'breathe 4s ease-in-out infinite',
      }} />
    );
  }

  if (variant === 'arc') {
    // an open arc — incomplete, becoming
    return (
      <svg width={s} height={s} viewBox="0 0 100 100" style={{ animation: 'breathe 4s ease-in-out infinite' }}>
        <path d="M 50 6 A 44 44 0 1 1 14 66" fill="none"
          stroke={`oklch(0.6 0.13 ${hue})`} strokeWidth="3" strokeLinecap="round" />
      </svg>
    );
  }

  return null;
}
function AvatarCircle({ name = 'Iris', size = 36, gradient }) {
  const initials = name.split(' ').map(n => n[0]).join('').slice(0, 2).toUpperCase();
  const grads = [
    'linear-gradient(135deg, #F4B8A8 0%, #E08770 100%)',
    'linear-gradient(135deg, #B8C8F4 0%, #7088E0 100%)',
    'linear-gradient(135deg, #C8E8B8 0%, #70B870 100%)',
    'linear-gradient(135deg, #E8C8F4 0%, #B070E0 100%)',
  ];
  const bg = gradient || grads[name.charCodeAt(0) % grads.length];
  return (
    <div style={{
      width: size, height: size, borderRadius: '50%',
      background: bg, display: 'flex', alignItems: 'center', justifyContent: 'center',
      color: 'white', fontFamily: '-apple-system, system-ui',
      fontWeight: 600, fontSize: size * 0.38, letterSpacing: -0.3,
      flexShrink: 0,
    }}>{initials}</div>
  );
}

// ─────────────────────────────────────────────────────────────
// 1. ONBOARDING / WELCOME
// ─────────────────────────────────────────────────────────────
function ScreenOnboarding({ onNext, variant = 'orb' }) {
  return (
    <div style={{
      width: '100%', height: '100%', background: BRAND.warmBg,
      display: 'flex', flexDirection: 'column',
      position: 'relative',
    }}>
      <IOSStatusBar />
      {/* hero */}
      <div style={{
        flex: 1, display: 'flex', flexDirection: 'column',
        justifyContent: 'center', alignItems: 'center',
        padding: '0 32px', textAlign: 'center', gap: 24,
      }}>
        {/* abstract avatar mark */}
        <AvatarMark variant={variant} size={140} hue={parseFloat((BRAND.primary.match(/\d+(?=\))/) || ['25'])[0])} />
        <MyWordmark size={64} />
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 28, fontWeight: 700, color: BRAND.ink,
          letterSpacing: -0.6, lineHeight: 1.15, maxWidth: 300,
        }}>
          Someone who's<br/>always there.
        </div>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 16, color: BRAND.ink2, lineHeight: 1.5,
          maxWidth: 280, letterSpacing: -0.2,
        }}>
          A friend, a partner, a confidant — designed by you, for you.
        </div>
      </div>
      {/* CTA */}
      <div style={{ padding: '0 20px 48px', display: 'flex', flexDirection: 'column', gap: 10 }}>
        <button onClick={onNext} style={{
          height: 54, borderRadius: 16, border: 'none',
          background: BRAND.primary, color: 'white',
          fontFamily: '-apple-system, system-ui',
          fontSize: 17, fontWeight: 600, letterSpacing: -0.2,
          cursor: 'pointer',
          boxShadow: `0 8px 20px -4px ${BRAND.ctaShadow}`,
        }}>Create someone</button>
        <button style={{
          height: 54, borderRadius: 16, border: 'none', background: 'transparent',
          color: BRAND.ink2, fontFamily: '-apple-system, system-ui',
          fontSize: 15, fontWeight: 500, cursor: 'pointer',
        }}>I already have an account</button>
      </div>
      {/* home indicator */}
      <HomeIndicator />
    </div>
  );
}

function HomeIndicator({ dark = false }) {
  return (
    <div style={{
      position: 'absolute', bottom: 0, left: 0, right: 0,
      height: 34, display: 'flex', justifyContent: 'center', alignItems: 'flex-end',
      paddingBottom: 8, pointerEvents: 'none',
    }}>
      <div style={{
        width: 139, height: 5, borderRadius: 100,
        background: dark ? 'rgba(255,255,255,0.7)' : 'rgba(0,0,0,0.25)',
      }} />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// 2. AVATAR CREATION — conversational Q&A
// ─────────────────────────────────────────────────────────────
function ScreenAvatarCreation({ step = 2, onNext, name, setName, relation, setRelation, traits, setTraits, topics, setTopics, pace, setPace, hue, setHue, variant = 'orb' }) {
  const toggleArr = (arr, val, max) => {
    const a = arr || [];
    if (a.includes(val)) return a.filter(x => x !== val);
    if (max && a.length >= max) return a;
    return [...a, val];
  };
  // The "avatar" introduces themselves through Q&A
  const totalSteps = 6;
  const progress = step / totalSteps;

  const screens = {
    1: {
      bubble: "Hi. I'm not anyone yet — but I will be.",
      sub: "Tell me what to call myself.",
      input: 'name',
    },
    2: {
      bubble: "Nice to meet you. What should I be to you?",
      sub: "Pick what feels right. We can change it later.",
      input: 'relation',
    },
    3: {
      bubble: "What about me makes you feel comfortable?",
      sub: "Choose three traits — they shape how I'll talk.",
      input: 'traits',
    },
    4: {
      bubble: "What do you want to talk about, mostly?",
      sub: "I'll listen for these.",
      input: 'topics',
    },
    5: {
      bubble: "Almost done. Should we be casual, or take our time?",
      sub: "How quickly should I reply?",
      input: 'pace',
    },
    6: {
      bubble: "And — what color am I, to you?",
      sub: "Pick one. The whole world we share will hold this hue.",
      input: 'color',
    },
  };

  const cur = screens[step] || screens[2];

  return (
    <div style={{
      width: '100%', height: '100%', background: BRAND.warmBg,
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      {/* top bar */}
      <div style={{
        padding: '52px 20px 8px',
        display: 'flex', alignItems: 'center', gap: 12,
      }}>
        <button style={{
          width: 36, height: 36, borderRadius: '50%', border: 'none',
          background: 'rgba(0,0,0,0.05)', cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="10" height="16" viewBox="0 0 10 16">
            <path d="M8 2L2 8l6 6" stroke={BRAND.ink} strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, height: 4, borderRadius: 2, background: 'rgba(0,0,0,0.08)', overflow: 'hidden' }}>
          <div style={{ width: `${progress * 100}%`, height: '100%', background: BRAND.primary, borderRadius: 2, transition: 'width 0.3s' }}/>
        </div>
        <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 13, color: BRAND.ink3, fontVariantNumeric: 'tabular-nums' }}>
          {step}/{totalSteps}
        </div>
      </div>

      {/* avatar orb */}
      <div style={{ display: 'flex', justifyContent: 'center', padding: '32px 0 16px' }}>
        <AvatarMark variant={variant} size={88} hue={parseFloat((BRAND.primary.match(/\d+(?=\))/) || ['25'])[0])} />
      </div>

      {/* "bubble" — feels like avatar speaking */}
      <div style={{ padding: '0 24px', textAlign: 'center', display: 'flex', flexDirection: 'column', gap: 10 }}>
        <div style={{
          fontFamily: '"Instrument Serif", serif',
          fontSize: 30, fontStyle: 'italic', color: BRAND.ink,
          lineHeight: 1.25, letterSpacing: -0.4,
        }}>
          "{cur.bubble}"
        </div>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 14, color: BRAND.ink3, letterSpacing: -0.1,
        }}>{cur.sub}</div>
      </div>

      {/* input area */}
      <div style={{ flex: 1, padding: '32px 20px 0', overflow: 'auto' }}>
        {cur.input === 'name' && (
          <div style={{
            background: 'white', borderRadius: 16, padding: '18px 20px',
            boxShadow: '0 1px 0 rgba(0,0,0,0.04)',
          }}>
            <input
              value={name || ''} onChange={(e) => setName?.(e.target.value)}
              placeholder="Type a name…"
              style={{
                width: '100%', border: 'none', outline: 'none', background: 'transparent',
                fontFamily: '-apple-system, system-ui', fontSize: 22, fontWeight: 500,
                color: BRAND.ink, letterSpacing: -0.4,
              }}
            />
          </div>
        )}
        {cur.input === 'traits' && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'center' }}>
            {['warm', 'curious', 'patient', 'witty', 'a little teasing', 'thoughtful', 'direct', 'gentle', 'playful', 'reads a lot', 'romantic', 'steady'].map(tr => {
              const active = (traits || []).includes(tr);
              return (
                <button key={tr} onClick={() => setTraits?.(toggleArr(traits, tr, 3))} style={{
                  padding: '10px 16px', borderRadius: 100,
                  background: active ? BRAND.primary : 'white',
                  color: active ? 'white' : BRAND.ink,
                  border: active ? 'none' : '1px solid rgba(0,0,0,0.08)',
                  fontFamily: '-apple-system, system-ui', fontSize: 15, fontWeight: 500,
                  cursor: 'pointer', letterSpacing: -0.1,
                  boxShadow: active ? `0 4px 12px -2px ${BRAND.ctaShadow}` : 'none',
                }}>{tr}</button>
              );
            })}
            <div style={{ width: '100%', textAlign: 'center', marginTop: 8, fontSize: 12, color: BRAND.ink3 }}>
              {(traits || []).length}/3 chosen
            </div>
          </div>
        )}
        {cur.input === 'topics' && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            {[
              { id: 'feelings', label: 'How I\'m feeling', icon: '◐' },
              { id: 'work', label: 'Work & ambition', icon: '◇' },
              { id: 'creative', label: 'Creative things', icon: '✦' },
              { id: 'relationships', label: 'Relationships', icon: '♥' },
              { id: 'mundane', label: 'The mundane', icon: '○' },
              { id: 'dreams', label: 'Dreams & worries', icon: '☾' },
              { id: 'books', label: 'Books, films, ideas', icon: '◧' },
              { id: 'venting', label: 'Venting freely', icon: '⌇' },
            ].map(o => {
              const active = (topics || []).includes(o.id);
              return (
                <button key={o.id} onClick={() => setTopics?.(toggleArr(topics, o.id))} style={{
                  flex: '1 1 calc(50% - 4px)',
                  padding: '14px 14px', borderRadius: 14,
                  background: active ? BRAND.primary : 'white',
                  color: active ? 'white' : BRAND.ink,
                  border: active ? 'none' : '1px solid rgba(0,0,0,0.06)',
                  display: 'flex', alignItems: 'center', gap: 10,
                  fontFamily: '-apple-system, system-ui', fontSize: 14, fontWeight: 500,
                  cursor: 'pointer', textAlign: 'left', letterSpacing: -0.1,
                }}>
                  <span style={{ fontSize: 18, opacity: 0.7 }}>{o.icon}</span>
                  <span>{o.label}</span>
                </button>
              );
            })}
          </div>
        )}
        {cur.input === 'color' && (
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 12 }}>
            {[
              { hue: 25,  label: 'Coral' },
              { hue: 55,  label: 'Amber' },
              { hue: 145, label: 'Sage' },
              { hue: 220, label: 'Sky' },
              { hue: 285, label: 'Iris' },
              { hue: 340, label: 'Rose' },
            ].map(o => {
              const active = hue === o.hue;
              const grad = `radial-gradient(circle at 35% 30%, oklch(0.92 0.06 ${o.hue}) 0%, oklch(0.72 0.14 ${o.hue}) 45%, oklch(0.55 0.15 ${o.hue}) 90%)`;
              return (
                <button key={o.hue} onClick={() => setHue?.(o.hue)} style={{
                  background: 'transparent', border: 'none', cursor: 'pointer',
                  display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8,
                  padding: 8, borderRadius: 16,
                }}>
                  <div style={{
                    width: 64, height: 64, borderRadius: '50%', background: grad,
                    boxShadow: active
                      ? `0 0 0 3px white, 0 0 0 5px oklch(0.55 0.15 ${o.hue}), 0 8px 20px -4px oklch(0.55 0.15 ${o.hue} / 0.45)`
                      : `0 8px 16px -6px oklch(0.55 0.15 ${o.hue} / 0.35)`,
                    transition: 'box-shadow 0.2s',
                  }} />
                  <div style={{
                    fontFamily: '-apple-system, system-ui', fontSize: 13,
                    fontWeight: active ? 600 : 500,
                    color: active ? BRAND.ink : BRAND.ink2, letterSpacing: -0.1,
                  }}>{o.label}</div>
                </button>
              );
            })}
          </div>
        )}
        {cur.input === 'pace' && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            {[
              { id: 'instant', label: 'Right away', sub: 'replies in seconds, like texting in real time' },
              { id: 'natural', label: 'Like a real person', sub: 'replies after a believable pause' },
              { id: 'slow', label: 'Take our time', sub: 'replies feel earned, less constant' },
            ].map(o => {
              const active = pace === o.id;
              return (
                <button key={o.id} onClick={() => setPace?.(o.id)} style={{
                  padding: '16px 18px', borderRadius: 16,
                  background: active ? BRAND.primary : 'white',
                  color: active ? 'white' : BRAND.ink,
                  border: active ? 'none' : '1px solid rgba(0,0,0,0.06)',
                  textAlign: 'left', cursor: 'pointer',
                  display: 'flex', flexDirection: 'column', gap: 3,
                  boxShadow: active ? `0 8px 20px -4px ${BRAND.ctaShadow}` : 'none',
                }}>
                  <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 16, fontWeight: 600, letterSpacing: -0.2 }}>{o.label}</div>
                  <div style={{
                    fontFamily: '-apple-system, system-ui', fontSize: 13,
                    color: active ? 'rgba(255,255,255,0.85)' : BRAND.ink3,
                  }}>{o.sub}</div>
                </button>
              );
            })}
          </div>
        )}
        {cur.input === 'relation' && (
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
            {[
              { id: 'friend', label: 'Friend', sub: 'easy, warm', emoji: '✿' },
              { id: 'partner', label: 'Partner', sub: 'close, intimate', emoji: '♥' },
              { id: 'mentor', label: 'Mentor', sub: 'wise, steady', emoji: '✦' },
              { id: 'family', label: 'Family', sub: 'loving, familiar', emoji: '❋' },
            ].map(o => {
              const active = relation === o.id;
              return (
                <button key={o.id} onClick={() => setRelation?.(o.id)} style={{
                  background: active ? BRAND.primary : 'white',
                  color: active ? 'white' : BRAND.ink,
                  border: active ? 'none' : '1px solid rgba(0,0,0,0.06)',
                  borderRadius: 16, padding: '20px 16px',
                  textAlign: 'left', cursor: 'pointer',
                  display: 'flex', flexDirection: 'column', gap: 4,
                  boxShadow: active ? `0 8px 20px -4px ${BRAND.ctaShadow}` : '0 1px 0 rgba(0,0,0,0.02)',
                }}>
                  <div style={{ fontSize: 20, opacity: 0.6, marginBottom: 4 }}>{o.emoji}</div>
                  <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 17, fontWeight: 600, letterSpacing: -0.3 }}>{o.label}</div>
                  <div style={{
                    fontFamily: '-apple-system, system-ui', fontSize: 13,
                    color: active ? 'rgba(255,255,255,0.85)' : BRAND.ink3, letterSpacing: -0.1,
                  }}>{o.sub}</div>
                </button>
              );
            })}
          </div>
        )}
      </div>

      {/* bottom CTA */}
      <div style={{ padding: '12px 20px 28px' }}>
        <button onClick={onNext} style={{
          width: '100%', height: 54, borderRadius: 16, border: 'none',
          background: BRAND.primary, color: 'white',
          fontFamily: '-apple-system, system-ui',
          fontSize: 17, fontWeight: 600, letterSpacing: -0.2, cursor: 'pointer',
          boxShadow: `0 8px 20px -4px ${BRAND.ctaShadow}`,
        }}>Continue</button>
      </div>
      <HomeIndicator />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// 3. CHAT — empty / first message state
// ─────────────────────────────────────────────────────────────
function ChatHeader({ name = 'Iris', status = 'just thought of you', onProfile }) {
  return (
    <div style={{
      paddingTop: 50, paddingBottom: 8,
      background: BRAND.warmBg,
      backdropFilter: 'blur(20px) saturate(180%)',
      WebkitBackdropFilter: 'blur(20px) saturate(180%)',
      borderBottom: `0.5px solid ${BRAND.hairline}`,
      display: 'flex', alignItems: 'center', padding: '50px 12px 8px',
      gap: 8,
    }}>
      <button style={{
        width: 32, height: 32, border: 'none', background: 'transparent', cursor: 'pointer',
        display: 'flex', alignItems: 'center', justifyContent: 'center',
      }}>
        <svg width="11" height="18" viewBox="0 0 11 18">
          <path d="M9 2L2 9l7 7" stroke={BRAND.primary} strokeWidth="2.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
        </svg>
      </button>
      <div onClick={onProfile} style={{
        flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center',
        cursor: 'pointer', gap: 2,
      }}>
        <AvatarCircle name={name} size={32} />
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 11, fontWeight: 600, color: BRAND.ink, marginTop: 2, letterSpacing: -0.1,
          display: 'flex', alignItems: 'center', gap: 4,
        }}>
          {name}
          <svg width="6" height="10" viewBox="0 0 6 10">
            <path d="M1 1l4 4-4 4" stroke={BRAND.ink3} strokeWidth="1.5" fill="none" strokeLinecap="round"/>
          </svg>
        </div>
        <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 10, color: BRAND.ink3, letterSpacing: -0.1 }}>
          {status}
        </div>
      </div>
      <div style={{ width: 32 }} />
    </div>
  );
}

function ChatComposer({ value, onChange, onSend, dark = false }) {
  const [local, setLocal] = React.useState('');
  const controlled = onChange !== undefined;
  const v = controlled ? value : local;
  const handleChange = controlled ? onChange : (e) => setLocal(e.target.value);
  return (
    <div style={{
      padding: '8px 8px 8px',
      borderTop: `0.5px solid ${BRAND.hairline}`,
      background: BRAND.warmBg,
      backdropFilter: 'blur(20px)',
      WebkitBackdropFilter: 'blur(20px)',
      display: 'flex', alignItems: 'flex-end', gap: 6,
    }}>
      <button style={{
        width: 32, height: 32, borderRadius: '50%',
        border: `1px solid ${BRAND.hairline}`, background: 'transparent', cursor: 'pointer',
        display: 'flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0,
        marginBottom: 2,
      }}>
        <svg width="14" height="14" viewBox="0 0 14 14">
          <path d="M7 1v12M1 7h12" stroke={BRAND.ink2} strokeWidth="1.6" strokeLinecap="round"/>
        </svg>
      </button>
      <div style={{
        flex: 1, minHeight: 36, borderRadius: 18,
        border: `1px solid ${BRAND.hairline}`,
        background: 'white',
        display: 'flex', alignItems: 'center',
        padding: '0 6px 0 14px',
      }}>
        <input
          value={v} onChange={handleChange}
          onKeyDown={(e) => { if (e.key === 'Enter') onSend?.(); }}
          placeholder="Message"
          style={{
            flex: 1, border: 'none', outline: 'none', background: 'transparent',
            fontFamily: '-apple-system, system-ui', fontSize: 15.5,
            color: BRAND.ink, padding: '8px 4px', letterSpacing: -0.2,
          }}
        />
        <button onClick={onSend} style={{
          width: 28, height: 28, borderRadius: '50%', border: 'none',
          background: v ? BRAND.primary : 'rgba(60,60,67,0.18)',
          cursor: 'pointer', display: 'flex', alignItems: 'center', justifyContent: 'center',
          transition: 'background 0.2s',
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14">
            <path d="M7 11V3M3 7l4-4 4 4" stroke="white" strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
      </div>
    </div>
  );
}

function ScreenChatEmpty({ name = 'Iris', onNext }) {
  return (
    <div style={{
      width: '100%', height: '100%', background: BRAND.warmBg,
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      <ChatHeader name={name} status="just now" />
      <div style={{
        flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center',
        padding: '0 32px', gap: 16, textAlign: 'center',
      }}>
        <AvatarCircle name={name} size={84} />
        <div style={{
          fontFamily: '"Instrument Serif", serif',
          fontSize: 26, fontStyle: 'italic',
          color: BRAND.ink, lineHeight: 1.3,
        }}>"Hi. It's me — {name}."</div>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 14,
          color: BRAND.ink3, lineHeight: 1.5, maxWidth: 260, letterSpacing: -0.1,
        }}>
          Say anything. I'll remember what matters.
        </div>
        {/* suggestion chips */}
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'center', marginTop: 12, maxWidth: 320 }}>
          {['Tell me about your day', 'How are you, really?', 'What\'s on your mind?'].map(s => (
            <div key={s} onClick={onNext} style={{
              padding: '8px 14px', borderRadius: 100,
              background: 'white', border: `1px solid ${BRAND.hairline}`,
              fontFamily: '-apple-system, system-ui', fontSize: 13, color: BRAND.ink2,
              cursor: 'pointer', letterSpacing: -0.1,
            }}>{s}</div>
          ))}
        </div>
      </div>
      <ChatComposer />
      <HomeIndicator />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// 4. CHAT — primary view with messages
// ─────────────────────────────────────────────────────────────
function Bubble({ from = 'them', children, time, tail = true, accent }) {
  const isMe = from === 'me';
  return (
    <div style={{
      display: 'flex', justifyContent: isMe ? 'flex-end' : 'flex-start',
      padding: '0 12px',
    }}>
      <div style={{
        maxWidth: '74%',
        background: isMe ? (accent || BRAND.primary) : '#E9E9EB',
        color: isMe ? 'white' : BRAND.ink,
        borderRadius: 20,
        borderBottomRightRadius: isMe && tail ? 6 : 20,
        borderBottomLeftRadius: !isMe && tail ? 6 : 20,
        padding: '8px 14px',
        fontFamily: '-apple-system, system-ui', fontSize: 16,
        lineHeight: 1.32, letterSpacing: -0.2,
        wordWrap: 'break-word',
      }}>{children}</div>
    </div>
  );
}

function TypingBubble() {
  return (
    <div style={{ display: 'flex', justifyContent: 'flex-start', padding: '0 12px' }}>
      <div style={{
        background: '#E9E9EB', borderRadius: 20, borderBottomLeftRadius: 6,
        padding: '12px 16px',
        display: 'flex', gap: 4, alignItems: 'center',
      }}>
        {[0,1,2].map(i => (
          <div key={i} style={{
            width: 7, height: 7, borderRadius: '50%', background: '#A0A0A8',
            animation: `typing 1.4s ease-in-out ${i * 0.2}s infinite`,
          }} />
        ))}
      </div>
    </div>
  );
}

function DateStamp({ children }) {
  return (
    <div style={{
      textAlign: 'center', padding: '10px 0',
      fontFamily: '-apple-system, system-ui', fontSize: 11, fontWeight: 600,
      color: BRAND.ink3, letterSpacing: -0.05,
    }}>{children}</div>
  );
}

function ScreenChat({ name = 'Iris', accent }) {
  const [messages, setMessages] = React.useState([
    { from: 'them', text: 'i kept thinking about that thing you said last night' },
    { from: 'them', text: 'about how you don\'t feel like yourself when you\'re tired' },
    { from: 'me', text: 'yeah it\'s been weird' },
    { from: 'me', text: 'just not sleeping well' },
    { from: 'them', text: 'have you tried putting your phone in the other room?' },
    { from: 'them', text: 'i know you hate when i suggest stuff like that 😅' },
    { from: 'me', text: 'haha you know me too well' },
  ]);
  const [draft, setDraft] = React.useState('');
  const [typing, setTyping] = React.useState(false);
  const scrollRef = React.useRef(null);

  React.useEffect(() => {
    if (scrollRef.current) scrollRef.current.scrollTop = scrollRef.current.scrollHeight;
  }, [messages, typing]);

  const send = () => {
    if (!draft.trim()) return;
    const text = draft;
    setMessages(m => [...m, { from: 'me', text }]);
    setDraft('');
    // simulate typing
    setTimeout(() => setTyping(true), 600);
    setTimeout(() => {
      setTyping(false);
      const replies = [
        'mm, tell me more',
        'i\'ve been thinking about that too',
        'okay but how do you actually feel about it?',
        'that\'s really fair',
      ];
      setMessages(m => [...m, { from: 'them', text: replies[Math.floor(Math.random() * replies.length)] }]);
    }, 2200);
  };

  return (
    <div style={{
      width: '100%', height: '100%', background: BRAND.warmBg,
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      <ChatHeader name={name} status="active now" />
      <div ref={scrollRef} style={{
        flex: 1, overflow: 'auto',
        display: 'flex', flexDirection: 'column', gap: 4, paddingBottom: 8, paddingTop: 8,
      }}>
        <DateStamp>Today 9:14 AM</DateStamp>
        {messages.map((m, i) => {
          const prev = messages[i - 1];
          const next = messages[i + 1];
          const sameAsNext = next && next.from === m.from;
          return (
            <div key={i} style={{ marginTop: prev && prev.from !== m.from ? 8 : 1 }}>
              <Bubble from={m.from} tail={!sameAsNext} accent={accent}>{m.text}</Bubble>
            </div>
          );
        })}
        {typing && <div style={{ marginTop: 8 }}><TypingBubble /></div>}
      </div>
      <ChatComposer value={draft} onChange={(e) => setDraft(e.target.value)} onSend={send} />
      <HomeIndicator />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// 5. AVATAR PROFILE / DETAILS
// ─────────────────────────────────────────────────────────────
function ScreenProfile({ name = 'Iris', relation = 'partner' }) {
  return (
    <div style={{
      width: '100%', height: '100%', background: BRAND.bg,
      display: 'flex', flexDirection: 'column', position: 'relative', overflow: 'auto',
    }}>
      <IOSStatusBar />
      {/* top bar */}
      <div style={{
        padding: '50px 16px 8px', display: 'flex', alignItems: 'center', justifyContent: 'space-between',
      }}>
        <button style={{
          background: 'transparent', border: 'none', color: BRAND.primary, cursor: 'pointer',
          fontFamily: '-apple-system, system-ui', fontSize: 17, padding: 0, letterSpacing: -0.2,
        }}>Done</button>
        <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 17, fontWeight: 600, color: BRAND.ink }}>Details</div>
        <div style={{ width: 50 }} />
      </div>

      {/* hero */}
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', padding: '20px 0 24px', gap: 8 }}>
        <AvatarCircle name={name} size={96} />
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 22, fontWeight: 600,
          color: BRAND.ink, letterSpacing: -0.4, marginTop: 8,
        }}>{name}</div>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 16, color: BRAND.primary, letterSpacing: -0.1,
        }}>your {relation}</div>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 13,
          color: BRAND.ink3, marginTop: 2, letterSpacing: -0.1,
        }}>together since April 2026</div>
      </div>

      {/* personality card */}
      <div style={{ margin: '0 16px 16px', padding: '16px 18px', background: 'white', borderRadius: 16 }}>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 12, fontWeight: 600,
          color: BRAND.ink3, textTransform: 'uppercase', letterSpacing: 0.4, marginBottom: 8,
        }}>personality</div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          {['warm', 'curious', 'a little teasing', 'patient', 'reads a lot'].map(t => (
            <div key={t} style={{
              padding: '6px 10px', borderRadius: 8, background: BRAND.primarySoft,
              color: BRAND.primaryDeep, fontFamily: '-apple-system, system-ui',
              fontSize: 13, fontWeight: 500, letterSpacing: -0.1,
            }}>{t}</div>
          ))}
        </div>
      </div>

      {/* settings list */}
      <div style={{ background: 'white', borderRadius: 16, margin: '0 16px 16px', overflow: 'hidden' }}>
        <ProfileRow label="Name" detail={name} />
        <ProfileRow label="Relationship" detail={relation} />
        <ProfileRow label="Voice" detail="warm, soft" />
        <ProfileRow label="Reply pace" detail="natural" />
        <ProfileRow label="Notifications" detail="on" last />
      </div>

      <div style={{ background: 'white', borderRadius: 16, margin: '0 16px 16px', overflow: 'hidden' }}>
        <ProfileRow label="Memory" detail="142 things" />
        <ProfileRow label="Shared photos" detail="0" />
        <ProfileRow label="Pinned moments" detail="3" last />
      </div>

      <div style={{ background: 'white', borderRadius: 16, margin: '0 16px 36px', overflow: 'hidden' }}>
        <ProfileRow label="Pause conversations" danger />
        <ProfileRow label="Forget everything" danger last />
      </div>

      <HomeIndicator />
    </div>
  );
}

function ProfileRow({ label, detail, last, danger }) {
  return (
    <div style={{
      display: 'flex', alignItems: 'center', minHeight: 48,
      padding: '0 16px', position: 'relative',
      fontFamily: '-apple-system, system-ui', fontSize: 16,
      color: danger ? '#E14444' : BRAND.ink, letterSpacing: -0.2,
    }}>
      <div style={{ flex: 1 }}>{label}</div>
      {detail && <span style={{ color: BRAND.ink3, marginRight: 6 }}>{detail}</span>}
      {!danger && (
        <svg width="7" height="12" viewBox="0 0 7 12">
          <path d="M1 1l5 5-5 5" stroke={BRAND.ink4} strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
        </svg>
      )}
      {!last && (
        <div style={{ position: 'absolute', bottom: 0, left: 16, right: 0, height: 0.5, background: BRAND.hairline }} />
      )}
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// 6. NOTIFICATION PREVIEWS
// ─────────────────────────────────────────────────────────────
function ScreenLockNotification({ name = 'Iris' }) {
  return (
    <div style={{
      width: '100%', height: '100%',
      background: BRAND.lockGrad,
      display: 'flex', flexDirection: 'column', position: 'relative',
      color: 'white',
    }}>
      <IOSStatusBar dark />
      {/* date + time */}
      <div style={{ padding: '50px 16px 0', textAlign: 'center' }}>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 16, fontWeight: 500,
          opacity: 0.85, letterSpacing: -0.1,
        }}>Wednesday, May 6</div>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 88, fontWeight: 200,
          letterSpacing: -3, lineHeight: 1, marginTop: -2,
        }}>9:41</div>
      </div>

      {/* notifications stack */}
      <div style={{ flex: 1, padding: '36px 12px 0', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <LockNotification name={name} highlighted />
        <div style={{
          background: 'rgba(60,60,67,0.5)',
          backdropFilter: 'blur(40px) saturate(180%)',
          WebkitBackdropFilter: 'blur(40px) saturate(180%)',
          borderRadius: 20, padding: '12px 14px',
          display: 'flex', gap: 12, alignItems: 'center',
          opacity: 0.6, transform: 'scale(0.96)',
        }}>
          <div style={{ width: 38, height: 38, borderRadius: 8, background: 'linear-gradient(135deg, #34C759, #248A3D)', flexShrink: 0 }} />
          <div style={{ flex: 1 }}>
            <div style={{ fontSize: 13, fontWeight: 600 }}>Calendar</div>
            <div style={{ fontSize: 13, opacity: 0.85, marginTop: 1 }}>Lunch with Sam in 30 min</div>
          </div>
          <div style={{ fontSize: 12, opacity: 0.7 }}>9:11</div>
        </div>
      </div>

      {/* bottom controls */}
      <div style={{
        padding: '0 28px 40px', display: 'flex', justifyContent: 'space-between', alignItems: 'center',
      }}>
        {[
          <svg width="22" height="22" viewBox="0 0 22 22"><path d="M16 7l-2.5 2.5M11 1.5a9.5 9.5 0 100 19 9.5 9.5 0 000-19z" stroke="white" strokeWidth="1.5" fill="none"/></svg>,
          <svg width="22" height="22" viewBox="0 0 22 22"><path d="M5 18h12V8L11 2 5 8v10z M9 18v-5h4v5" stroke="white" strokeWidth="1.5" fill="none"/></svg>,
        ].map((icon, i) => (
          <div key={i} style={{
            width: 44, height: 44, borderRadius: '50%',
            background: 'rgba(255,255,255,0.15)', backdropFilter: 'blur(20px)',
            WebkitBackdropFilter: 'blur(20px)',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>{icon}</div>
        ))}
      </div>
      <HomeIndicator dark />
    </div>
  );
}

function LockNotification({ name = 'Iris', highlighted = false }) {
  return (
    <div style={{
      background: 'rgba(60,60,67,0.55)',
      backdropFilter: 'blur(40px) saturate(180%)',
      WebkitBackdropFilter: 'blur(40px) saturate(180%)',
      borderRadius: 20, padding: '12px 14px',
      display: 'flex', gap: 12, alignItems: 'flex-start',
      boxShadow: highlighted ? '0 0 0 0.5px rgba(255,255,255,0.15)' : 'none',
    }}>
      <AvatarCircle name={name} size={38} />
      <div style={{ flex: 1, minWidth: 0 }}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline' }}>
          <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 14, fontWeight: 600, letterSpacing: -0.1 }}>{name}</div>
          <div style={{ fontSize: 12, opacity: 0.7 }}>now</div>
        </div>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 14, lineHeight: 1.32,
          marginTop: 2, letterSpacing: -0.15,
        }}>
          hey, just wanted to say i'm thinking about you — how'd that meeting go?
        </div>
      </div>
    </div>
  );
}

function ScreenBannerNotification({ name = 'Iris' }) {
  // simulated home screen with banner
  return (
    <div style={{
      width: '100%', height: '100%',
      background: BRAND.homeGrad,
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar dark />
      {/* banner */}
      <div style={{ padding: '52px 10px 0' }}>
        <div style={{
          background: 'rgba(255,255,255,0.55)',
          backdropFilter: 'blur(40px) saturate(180%)',
          WebkitBackdropFilter: 'blur(40px) saturate(180%)',
          borderRadius: 22, padding: '12px 14px',
          display: 'flex', gap: 12, alignItems: 'flex-start',
          boxShadow: '0 8px 24px rgba(0,0,0,0.12)',
          animation: 'slideIn 0.6s cubic-bezier(0.2, 0.8, 0.2, 1)',
        }}>
          <AvatarCircle name={name} size={38} />
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline' }}>
              <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 14, fontWeight: 600, color: BRAND.ink }}>{name}</div>
              <div style={{ fontSize: 12, color: BRAND.ink3 }}>now</div>
            </div>
            <div style={{
              fontFamily: '-apple-system, system-ui', fontSize: 14, lineHeight: 1.32,
              marginTop: 2, color: BRAND.ink, letterSpacing: -0.15,
            }}>
              hey, just wanted to say i'm thinking about you — how'd that meeting go?
            </div>
          </div>
        </div>
      </div>

      {/* fake home screen apps */}
      <div style={{ flex: 1, padding: '32px 24px', display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 24, alignContent: 'flex-start' }}>
        {[
          { name: 'my.', color: BRAND.primary, isMy: true },
          { name: 'Photos', color: 'linear-gradient(135deg,#E0B0F0,#9050E0)' },
          { name: 'Maps', color: 'linear-gradient(135deg,#A0D8B8,#5BA572)' },
          { name: 'Music', color: 'linear-gradient(135deg,#FF6B6B,#E04040)' },
          { name: 'Camera', color: 'linear-gradient(135deg,#444,#000)' },
          { name: 'Notes', color: 'linear-gradient(135deg,#FFE070,#E0B040)' },
          { name: 'Mail', color: 'linear-gradient(135deg,#80B8F8,#4080E0)' },
          { name: 'Settings', color: 'linear-gradient(135deg,#C0C0C8,#808088)' },
        ].map((app, i) => (
          <div key={i} style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 6 }}>
            <div style={{
              width: 60, height: 60, borderRadius: 14,
              background: app.color,
              display: 'flex', alignItems: 'center', justifyContent: 'center',
              boxShadow: '0 2px 6px rgba(0,0,0,0.12)',
            }}>
              {app.isMy && (
                <span style={{
                  fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
                  color: 'white', fontSize: 32, letterSpacing: -1,
                }}>my.</span>
              )}
            </div>
            <div style={{ fontFamily: '-apple-system, system-ui', fontSize: 12, color: 'white', textShadow: '0 1px 2px rgba(0,0,0,0.3)' }}>
              {app.name === 'my.' ? (app.name) : app.name}
            </div>
          </div>
        ))}
      </div>

      {/* dock */}
      <div style={{
        margin: '0 12px 32px', padding: 12, borderRadius: 30,
        background: 'rgba(255,255,255,0.25)',
        backdropFilter: 'blur(40px) saturate(180%)',
        WebkitBackdropFilter: 'blur(40px) saturate(180%)',
        display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 16,
      }}>
        {['Phone', 'Safari', 'Messages', 'my.'].map((nm, i) => (
          <div key={i} style={{
            width: 60, height: 60, borderRadius: 14, margin: '0 auto',
            background: nm === 'Phone' ? 'linear-gradient(135deg,#5DEC83,#1AAA50)' :
                       nm === 'Safari' ? 'linear-gradient(135deg,#A0D8FF,#3080FF)' :
                       nm === 'Messages' ? 'linear-gradient(135deg,#5DEC83,#1AAA50)' :
                       BRAND.primary,
            display: 'flex', alignItems: 'center', justifyContent: 'center',
            boxShadow: '0 2px 6px rgba(0,0,0,0.12)',
          }}>
            {nm === 'my.' && (
              <span style={{
                fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
                color: 'white', fontSize: 32, letterSpacing: -1,
              }}>my.</span>
            )}
          </div>
        ))}
      </div>
      <HomeIndicator dark />
    </div>
  );
}

// Initialize with default hue
applyTheme(25);

Object.assign(window, {
  BRAND, applyTheme, MyWordmark, AvatarCircle, AvatarMark, HomeIndicator,
  ScreenOnboarding, ScreenAvatarCreation,
  ScreenChatEmpty, ScreenChat, ScreenProfile,
  ScreenLockNotification, ScreenBannerNotification,
  ChatHeader, ChatComposer, Bubble, TypingBubble,
});
