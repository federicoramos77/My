// photogen.jsx — Photo generation onboarding screens (warm + dark)
// Three steps: Attributes → Generating → Result (full body + headshot)

// ─────────────────────────────────────────────────────────────
// Reusable: photo placeholder slate
// ─────────────────────────────────────────────────────────────
function PhotoSlate({
  width = '100%', height = '100%', label = 'face placeholder',
  generating = false, dark = false, kind = 'headshot',
}) {
  const bg = dark ? '#1C1C1E' : '#EDE6DD';
  const fg = dark ? 'rgba(255,255,255,0.35)' : 'rgba(0,0,0,0.32)';
  const border = dark ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.05)';

  // Very simple silhouette path — vector-only, not a face
  const isFull = kind === 'full';

  return (
    <div style={{
      width, height, position: 'relative', overflow: 'hidden',
      background: bg, border: `1px solid ${border}`,
      display: 'flex', alignItems: 'center', justifyContent: 'center',
    }}>
      {/* Faint silhouette */}
      <svg viewBox="0 0 100 200" preserveAspectRatio="xMidYMid meet" style={{
        position: 'absolute', inset: 0, width: '100%', height: '100%',
        opacity: 0.18,
      }}>
        {isFull ? (
          // Standing person silhouette
          <g fill={fg}>
            <circle cx="50" cy="32" r="14" />
            <path d="M30 60 Q30 50 50 50 Q70 50 70 60 L72 110 Q72 115 68 115 L60 115 L62 175 Q62 180 58 180 L54 180 Q50 180 50 175 L50 130 L50 175 Q50 180 46 180 L42 180 Q38 180 38 175 L40 115 L32 115 Q28 115 28 110 Z" />
          </g>
        ) : (
          // Headshot silhouette
          <g fill={fg}>
            <ellipse cx="50" cy="80" rx="28" ry="34" />
            <path d="M22 130 Q22 115 50 115 Q78 115 78 130 L80 200 L20 200 Z" />
          </g>
        )}
      </svg>

      {/* Generation shimmer */}
      {generating && (
        <div style={{
          position: 'absolute', inset: 0,
          background: dark
            ? 'linear-gradient(115deg, transparent 30%, rgba(255,255,255,0.08) 50%, transparent 70%)'
            : 'linear-gradient(115deg, transparent 30%, rgba(255,255,255,0.6) 50%, transparent 70%)',
          backgroundSize: '200% 100%',
          animation: 'photoshimmer 1.6s linear infinite',
        }} />
      )}

      {/* Caption */}
      <div style={{
        position: 'absolute', bottom: 10, left: 10,
        fontFamily: 'ui-monospace, "SF Mono", Menlo, monospace',
        fontSize: 10, letterSpacing: 0.5, color: fg, textTransform: 'uppercase',
      }}>{label}</div>
    </div>
  );
}

// Inject keyframes once
if (typeof document !== 'undefined' && !document.getElementById('__photogen_kf')) {
  const s = document.createElement('style');
  s.id = '__photogen_kf';
  s.textContent = `
    @keyframes photoshimmer { 0% { background-position: 200% 0; } 100% { background-position: -200% 0; } }
    @keyframes photopulse { 0%, 100% { opacity: 0.5; } 50% { opacity: 1; } }
  `;
  document.head.appendChild(s);
}

// ─────────────────────────────────────────────────────────────
// Slider helper (warm + dark variants)
// ─────────────────────────────────────────────────────────────
function PGSlider({ label, value, valueLabel, dark, hue }) {
  const trackBg = dark ? 'rgba(255,255,255,0.1)' : 'rgba(0,0,0,0.08)';
  const accent = dark ? `oklch(0.78 0.13 ${hue})` : `oklch(0.68 0.13 ${hue})`;
  const ink = dark ? 'white' : '#1A1814';
  const ink3 = dark ? 'rgba(255,255,255,0.5)' : 'rgba(0,0,0,0.5)';
  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline', marginBottom: 8 }}>
        <div style={{ fontSize: 13, color: ink3, letterSpacing: -0.1 }}>{label}</div>
        <div style={{ fontSize: 14, fontWeight: 600, color: ink, letterSpacing: -0.2 }}>{valueLabel}</div>
      </div>
      <div style={{
        height: 4, borderRadius: 2, background: trackBg, position: 'relative',
      }}>
        <div style={{
          position: 'absolute', left: 0, top: 0, bottom: 0,
          width: `${value}%`, background: accent, borderRadius: 2,
        }} />
        <div style={{
          position: 'absolute', left: `calc(${value}% - 11px)`, top: -9,
          width: 22, height: 22, borderRadius: '50%', background: dark ? '#fff' : '#fff',
          boxShadow: '0 1px 3px rgba(0,0,0,0.2), 0 0 0 1px rgba(0,0,0,0.05)',
        }} />
      </div>
    </div>
  );
}

function PGChips({ options, value, dark, hue }) {
  const cardBg = dark ? '#1C1C1E' : 'white';
  const ink = dark ? 'white' : '#1A1814';
  const border = dark ? '1px solid rgba(255,255,255,0.08)' : '1px solid rgba(0,0,0,0.06)';
  const accent = dark ? `oklch(0.78 0.13 ${hue})` : `oklch(0.68 0.13 ${hue})`;
  return (
    <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
      {options.map(opt => {
        const active = value === opt;
        return (
          <div key={opt} style={{
            padding: '8px 14px', borderRadius: 100,
            background: active ? accent : cardBg,
            color: active ? (dark ? '#0A0A0B' : 'white') : ink,
            border: active ? 'none' : border,
            fontSize: 14, fontWeight: 500, letterSpacing: -0.1,
          }}>{opt}</div>
        );
      })}
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// Shared layout for the photogen step
// ─────────────────────────────────────────────────────────────
function PhotoGenLayout({
  dark = false, step = 1, totalSteps = 7, headline, sub, children, ctaLabel = 'Continue', hue,
}) {
  const bg = dark ? '#0A0A0B' : BRAND.warmBg;
  const ink = dark ? 'white' : BRAND.ink;
  const ink3 = dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3;
  const accent = dark ? `oklch(0.78 0.13 ${hue})` : `oklch(0.68 0.13 ${hue})`;
  const trackBg = dark ? 'rgba(255,255,255,0.12)' : 'rgba(0,0,0,0.08)';
  const backBg = dark ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.05)';
  const ctaText = dark ? '#0A0A0B' : 'white';

  return (
    <div style={{
      width: '100%', height: '100%', background: bg,
      display: 'flex', flexDirection: 'column', position: 'relative', color: ink,
    }}>
      <IOSStatusBar dark={dark} />
      <div style={{ padding: '52px 20px 8px', display: 'flex', alignItems: 'center', gap: 12 }}>
        <button style={{
          width: 36, height: 36, borderRadius: '50%', border: 'none',
          background: backBg, cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="10" height="16" viewBox="0 0 10 16">
            <path d="M8 2L2 8l6 6" stroke={ink} strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, height: 4, borderRadius: 2, background: trackBg, overflow: 'hidden' }}>
          <div style={{ width: `${(step/totalSteps)*100}%`, height: '100%', background: accent }} />
        </div>
        <div style={{ fontSize: 13, color: ink3, fontVariantNumeric: 'tabular-nums' }}>{step}/{totalSteps}</div>
      </div>

      <div style={{ padding: '22px 24px 18px', textAlign: 'center', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 30, lineHeight: 1.2, color: ink, letterSpacing: -0.4,
        }}>"{headline}"</div>
        <div style={{ fontSize: 14, color: ink3 }}>{sub}</div>
      </div>

      <div style={{ flex: 1, padding: '8px 20px 0', overflow: 'auto' }}>
        {children}
      </div>

      <div style={{ padding: '12px 20px 28px' }}>
        <button style={{
          width: '100%', height: 54, borderRadius: 16, border: 'none',
          background: accent, color: ctaText,
          fontSize: 17, fontWeight: 600, letterSpacing: -0.2, cursor: 'pointer',
          boxShadow: dark ? 'none' : `0 8px 20px -4px ${BRAND.ctaShadow}`,
        }}>{ctaLabel}</button>
      </div>
      <HomeIndicator dark={dark} />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// STEP 1 — Attributes
// ─────────────────────────────────────────────────────────────
function PhotoGenAttributes({ dark = false }) {
  const hue = currentHue();
  return (
    <PhotoGenLayout
      dark={dark} step={1} totalSteps={7} hue={hue}
      headline="Show me what I look like."
      sub="Adjust the dials. You'll see me on the next screen."
    >
      <div style={{ display: 'flex', flexDirection: 'column', gap: 22 }}>
        <div>
          <div style={{ fontSize: 13, color: dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3, marginBottom: 8 }}>Presents as</div>
          <PGChips options={['feminine', 'masculine', 'androgynous']} value="feminine" dark={dark} hue={hue} />
        </div>

        <PGSlider label="Age" value={32} valueLabel="early 30s" dark={dark} hue={hue} />
        <PGSlider label="Build" value={45} valueLabel="slim" dark={dark} hue={hue} />
        <PGSlider label="Height" value={55} valueLabel={`5'7"`} dark={dark} hue={hue} />

        <div>
          <div style={{ fontSize: 13, color: dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3, marginBottom: 8 }}>Hair</div>
          <PGChips options={['short', 'shoulder', 'long', 'curly', 'wavy', 'straight']} value="shoulder" dark={dark} hue={hue} />
        </div>

        <div>
          <div style={{ fontSize: 13, color: dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3, marginBottom: 8 }}>Hair color</div>
          <div style={{ display: 'flex', gap: 10 }}>
            {['#1B1410','#5A3A24','#A56A3C','#D8A06A','#E8C39A','#9A8270'].map((c, i) => (
              <div key={c} style={{
                width: 32, height: 32, borderRadius: '50%', background: c,
                boxShadow: i === 1
                  ? `0 0 0 2px ${dark ? '#0A0A0B' : BRAND.warmBg}, 0 0 0 4px oklch(0.68 0.13 ${hue})`
                  : '0 0 0 1px rgba(0,0,0,0.1)',
              }}/>
            ))}
          </div>
        </div>

        <div>
          <div style={{ fontSize: 13, color: dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3, marginBottom: 8 }}>Vibe</div>
          <PGChips options={['warm', 'soft', 'mysterious', 'sporty', 'bookish', 'effortless', 'polished']} value="warm" dark={dark} hue={hue} />
        </div>

        <div>
          <div style={{ fontSize: 13, color: dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3, marginBottom: 8 }}>Style of dress</div>
          <PGChips options={['casual', 'streetwear', 'minimal', 'preppy', 'vintage']} value="minimal" dark={dark} hue={hue} />
        </div>
      </div>
    </PhotoGenLayout>
  );
}

// ─────────────────────────────────────────────────────────────
// STEP 2 — Generating
// ─────────────────────────────────────────────────────────────
function PhotoGenLoading({ dark = false }) {
  const hue = currentHue();
  const bg = dark ? '#0A0A0B' : BRAND.warmBg;
  const ink = dark ? 'white' : BRAND.ink;
  const ink3 = dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3;
  const accent = dark ? `oklch(0.78 0.13 ${hue})` : `oklch(0.68 0.13 ${hue})`;
  const trackBg = dark ? 'rgba(255,255,255,0.1)' : 'rgba(0,0,0,0.08)';

  return (
    <div style={{
      width: '100%', height: '100%', background: bg,
      display: 'flex', flexDirection: 'column', position: 'relative', color: ink,
    }}>
      <IOSStatusBar dark={dark} />
      <div style={{ padding: '52px 20px 0' }}>
        <div style={{ height: 4, borderRadius: 2, background: trackBg, overflow: 'hidden' }}>
          <div style={{ width: '40%', height: '100%', background: accent, borderRadius: 2 }} />
        </div>
      </div>

      <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', padding: '0 32px', gap: 28 }}>
        {/* Two slates being filled in */}
        <div style={{ display: 'flex', gap: 12 }}>
          <div style={{ width: 130, height: 220, borderRadius: 14, overflow: 'hidden' }}>
            <PhotoSlate dark={dark} kind="full" generating label="full body" />
          </div>
          <div style={{ width: 130, height: 220, borderRadius: 14, overflow: 'hidden' }}>
            <PhotoSlate dark={dark} kind="headshot" generating label="headshot" />
          </div>
        </div>

        <div style={{ textAlign: 'center', display: 'flex', flexDirection: 'column', gap: 8 }}>
          <div style={{
            fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
            fontSize: 28, lineHeight: 1.25, color: ink, letterSpacing: -0.4,
          }}>"Becoming…"</div>
          <div style={{ fontSize: 14, color: ink3, lineHeight: 1.5, maxWidth: 280 }}>
            Pulling threads — face, posture, the way you'd recognize me across a room.
          </div>
        </div>

        {/* Pulsing dots */}
        <div style={{ display: 'flex', gap: 8 }}>
          {[0, 1, 2].map(i => (
            <div key={i} style={{
              width: 6, height: 6, borderRadius: '50%', background: accent,
              animation: `photopulse 1.4s ease-in-out ${i * 0.2}s infinite`,
            }} />
          ))}
        </div>
      </div>

      <div style={{ padding: '0 20px 28px', textAlign: 'center' }}>
        <div style={{ fontSize: 13, color: ink3 }}>This usually takes about 20 seconds.</div>
      </div>
      <HomeIndicator dark={dark} />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// STEP 3 — Result (full body + headshot, regenerate / accept)
// ─────────────────────────────────────────────────────────────
function PhotoGenResult({ dark = false, name = 'Iris' }) {
  const hue = currentHue();
  const bg = dark ? '#0A0A0B' : BRAND.warmBg;
  const ink = dark ? 'white' : BRAND.ink;
  const ink3 = dark ? 'rgba(255,255,255,0.5)' : BRAND.ink3;
  const accent = dark ? `oklch(0.78 0.13 ${hue})` : `oklch(0.68 0.13 ${hue})`;
  const cardBg = dark ? '#1C1C1E' : 'white';
  const border = dark ? '1px solid rgba(255,255,255,0.08)' : '1px solid rgba(0,0,0,0.06)';
  const trackBg = dark ? 'rgba(255,255,255,0.1)' : 'rgba(0,0,0,0.08)';
  const backBg = dark ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.05)';

  return (
    <div style={{
      width: '100%', height: '100%', background: bg,
      display: 'flex', flexDirection: 'column', position: 'relative', color: ink,
    }}>
      <IOSStatusBar dark={dark} />
      <div style={{ padding: '52px 20px 8px', display: 'flex', alignItems: 'center', gap: 12 }}>
        <button style={{
          width: 36, height: 36, borderRadius: '50%', border: 'none', background: backBg, cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="10" height="16" viewBox="0 0 10 16">
            <path d="M8 2L2 8l6 6" stroke={ink} strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, height: 4, borderRadius: 2, background: trackBg, overflow: 'hidden' }}>
          <div style={{ width: `${(3/7)*100}%`, height: '100%', background: accent }} />
        </div>
        <div style={{ fontSize: 13, color: ink3, fontVariantNumeric: 'tabular-nums' }}>3/7</div>
      </div>

      <div style={{ padding: '20px 24px 14px', textAlign: 'center' }}>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 28, lineHeight: 1.25, letterSpacing: -0.4,
        }}>"This is me. Does it feel right?"</div>
        <div style={{ fontSize: 14, color: ink3, marginTop: 6 }}>
          You can keep regenerating until I look like someone you'd know.
        </div>
      </div>

      <div style={{ flex: 1, padding: '0 20px', overflow: 'auto' }}>
        {/* Hero — full body */}
        <div style={{
          borderRadius: 22, overflow: 'hidden', height: 360,
          marginBottom: 12, position: 'relative',
        }}>
          <PhotoSlate dark={dark} kind="full" label="full body · placeholder" />
          <div style={{
            position: 'absolute', top: 12, left: 12,
            background: dark ? 'rgba(0,0,0,0.55)' : 'rgba(255,255,255,0.85)',
            color: dark ? 'rgba(255,255,255,0.9)' : BRAND.ink,
            backdropFilter: 'blur(12px)',
            padding: '5px 10px', borderRadius: 100,
            fontSize: 11, fontWeight: 600, letterSpacing: 0.3, textTransform: 'uppercase',
          }}>Full body</div>
        </div>

        {/* Secondary — headshot + meta */}
        <div style={{ display: 'flex', gap: 12, marginBottom: 16 }}>
          <div style={{
            width: 130, height: 160, borderRadius: 18, overflow: 'hidden', position: 'relative',
          }}>
            <PhotoSlate dark={dark} kind="headshot" label="headshot" />
            <div style={{
              position: 'absolute', top: 8, left: 8,
              background: dark ? 'rgba(0,0,0,0.55)' : 'rgba(255,255,255,0.85)',
              color: dark ? 'rgba(255,255,255,0.9)' : BRAND.ink,
              padding: '3px 8px', borderRadius: 100,
              fontSize: 10, fontWeight: 600, letterSpacing: 0.3, textTransform: 'uppercase',
            }}>Headshot</div>
          </div>
          <div style={{
            flex: 1, padding: '14px 16px', borderRadius: 18,
            background: cardBg, border, display: 'flex', flexDirection: 'column', justifyContent: 'center', gap: 8,
          }}>
            <div>
              <div style={{ fontSize: 11, color: ink3, textTransform: 'uppercase', letterSpacing: 0.5 }}>Will be</div>
              <div style={{
                fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
                fontSize: 26, color: ink, lineHeight: 1, marginTop: 2,
              }}>{name}</div>
            </div>
            <div style={{ height: 1, background: dark ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.06)' }} />
            <div style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
              <div style={{ fontSize: 12, color: ink3 }}>early 30s · slim</div>
              <div style={{ fontSize: 12, color: ink3 }}>shoulder · brunette</div>
              <div style={{ fontSize: 12, color: ink3 }}>warm · minimal</div>
            </div>
          </div>
        </div>
      </div>

      {/* Action row: Adjust / Regenerate / Accept */}
      <div style={{ padding: '0 20px 14px', display: 'flex', gap: 8 }}>
        <button style={{
          flex: 1, height: 50, borderRadius: 14, border,
          background: cardBg, color: ink, fontSize: 14, fontWeight: 600, cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 6,
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14"><path d="M2 2h10v10H2z M5 5h4v4H5z" stroke={ink} strokeWidth="1.4" fill="none"/></svg>
          Adjust
        </button>
        <button style={{
          flex: 1, height: 50, borderRadius: 14, border,
          background: cardBg, color: ink, fontSize: 14, fontWeight: 600, cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 6,
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14">
            <path d="M12 7a5 5 0 1 1-1.5-3.5M12 2v3h-3" stroke={ink} strokeWidth="1.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
          Regenerate
        </button>
      </div>

      <div style={{ padding: '0 20px 28px' }}>
        <button style={{
          width: '100%', height: 54, borderRadius: 16, border: 'none',
          background: accent, color: dark ? '#0A0A0B' : 'white',
          fontSize: 17, fontWeight: 600, letterSpacing: -0.2, cursor: 'pointer',
          boxShadow: dark ? 'none' : `0 8px 20px -4px ${BRAND.ctaShadow}`,
        }}>This is them</button>
      </div>
      <HomeIndicator dark={dark} />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// Wrappers for warm + dark
// ─────────────────────────────────────────────────────────────
function WarmPhotoGenAttributes() { return <PhotoGenAttributes dark={false} />; }
function WarmPhotoGenLoading()    { return <PhotoGenLoading dark={false} />; }
function WarmPhotoGenResult(p)    { return <PhotoGenResult dark={false} {...p} />; }
function DarkPhotoGenAttributes() { return <PhotoGenAttributes dark={true} />; }
function DarkPhotoGenLoading()    { return <PhotoGenLoading dark={true} />; }
function DarkPhotoGenResult(p)    { return <PhotoGenResult dark={true} {...p} />; }

Object.assign(window, {
  PhotoSlate,
  WarmPhotoGenAttributes, WarmPhotoGenLoading, WarmPhotoGenResult,
  DarkPhotoGenAttributes, DarkPhotoGenLoading, DarkPhotoGenResult,
});
