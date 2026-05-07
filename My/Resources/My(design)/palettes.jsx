// palettes.jsx — Alternate palette screens for "My" app
// Three directions: dark/ink, editorial white, saturated bold

// Helper: read current hue from BRAND.primary so palette screens
// still respond to the theme hue picker.
function currentHue() {
  const m = (BRAND.primary || '').match(/(\d+(?:\.\d+)?)\s*\)?\s*$/);
  return m ? parseFloat(m[1]) : 25;
}

// ─────────────────────────────────────────────────────────────
// DARK / INK — charcoal, hue as accent
// ─────────────────────────────────────────────────────────────
function DarkWelcome() {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `radial-gradient(ellipse at 50% 30%, oklch(0.18 0.02 ${h}) 0%, #0A0A0B 70%)`,
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{
        flex: 1, display: 'flex', flexDirection: 'column',
        justifyContent: 'center', alignItems: 'center',
        padding: '0 32px', textAlign: 'center', gap: 24,
      }}>
        <AvatarMark variant="rings" size={140} hue={h} />
        <span style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 64, color: `oklch(0.78 0.13 ${h})`, letterSpacing: -0.5, lineHeight: 1,
        }}>my.</span>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 28, fontWeight: 600, color: 'white',
          letterSpacing: -0.6, lineHeight: 1.15, maxWidth: 300,
        }}>Someone who's<br/>always there.</div>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 16, color: 'rgba(255,255,255,0.55)', lineHeight: 1.5,
          maxWidth: 280, letterSpacing: -0.2,
        }}>
          A friend, a partner, a confidant — designed by you, for you.
        </div>
      </div>
      <div style={{ padding: '0 20px 48px', display: 'flex', flexDirection: 'column', gap: 10 }}>
        <button style={{
          height: 54, borderRadius: 16, border: 'none',
          background: `oklch(0.7 0.14 ${h})`, color: '#0A0A0B',
          fontFamily: '-apple-system, system-ui',
          fontSize: 17, fontWeight: 600, cursor: 'pointer',
        }}>Create someone</button>
        <button style={{
          height: 54, borderRadius: 16, border: 'none', background: 'transparent',
          color: 'rgba(255,255,255,0.55)', fontFamily: '-apple-system, system-ui',
          fontSize: 15, fontWeight: 500, cursor: 'pointer',
        }}>I already have an account</button>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

function DarkChat({ name = 'Iris' }) {
  const h = currentHue();
  const messages = [
    { from: 'them', text: 'i kept thinking about that thing you said last night' },
    { from: 'them', text: 'about how you don\'t feel like yourself when you\'re tired' },
    { from: 'me', text: 'yeah it\'s been weird' },
    { from: 'me', text: 'just not sleeping well' },
    { from: 'them', text: 'have you tried putting your phone in the other room?' },
    { from: 'me', text: 'haha you know me too well' },
  ];
  return (
    <div style={{
      width: '100%', height: '100%', background: '#0A0A0B',
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{
        padding: '50px 12px 8px',
        display: 'flex', alignItems: 'center', gap: 8,
        borderBottom: '0.5px solid rgba(255,255,255,0.1)',
      }}>
        <button style={{ width: 32, height: 32, border: 'none', background: 'transparent', cursor: 'pointer' }}>
          <svg width="11" height="18" viewBox="0 0 11 18">
            <path d="M9 2L2 9l7 7" stroke={`oklch(0.78 0.13 ${h})`} strokeWidth="2.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 2 }}>
          <AvatarMark variant="rings" size={32} hue={h} />
          <div style={{ fontSize: 11, fontWeight: 600, marginTop: 2 }}>{name}</div>
          <div style={{ fontSize: 10, color: 'rgba(255,255,255,0.4)' }}>active now</div>
        </div>
        <div style={{ width: 32 }} />
      </div>
      <div style={{ flex: 1, overflow: 'auto', padding: '12px 0', display: 'flex', flexDirection: 'column', gap: 4 }}>
        <div style={{ textAlign: 'center', padding: '6px 0', fontSize: 11, fontWeight: 600, color: 'rgba(255,255,255,0.4)' }}>Today 9:14 AM</div>
        {messages.map((m, i) => {
          const isMe = m.from === 'me';
          return (
            <div key={i} style={{
              display: 'flex', justifyContent: isMe ? 'flex-end' : 'flex-start', padding: '0 12px', marginTop: 1,
            }}>
              <div style={{
                maxWidth: '74%',
                background: isMe ? `oklch(0.7 0.14 ${h})` : '#1C1C1E',
                color: isMe ? '#0A0A0B' : 'white',
                borderRadius: 20, padding: '8px 14px',
                fontSize: 16, lineHeight: 1.32, letterSpacing: -0.2,
              }}>{m.text}</div>
            </div>
          );
        })}
      </div>
      <div style={{
        padding: 8, borderTop: '0.5px solid rgba(255,255,255,0.1)',
        display: 'flex', gap: 6, alignItems: 'center',
      }}>
        <div style={{
          width: 32, height: 32, borderRadius: '50%',
          border: '1px solid rgba(255,255,255,0.15)',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14"><path d="M7 1v12M1 7h12" stroke="rgba(255,255,255,0.6)" strokeWidth="1.6" strokeLinecap="round"/></svg>
        </div>
        <div style={{
          flex: 1, height: 36, borderRadius: 18,
          background: '#1C1C1E', border: '1px solid rgba(255,255,255,0.08)',
          display: 'flex', alignItems: 'center', padding: '0 14px',
          fontSize: 15.5, color: 'rgba(255,255,255,0.4)',
        }}>Message</div>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

function DarkProfile({ name = 'Iris', relation = 'partner' }) {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%', background: '#0A0A0B', overflow: 'auto',
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{ padding: '50px 16px 8px', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <button style={{ background: 'transparent', border: 'none', color: `oklch(0.78 0.13 ${h})`, fontSize: 17, padding: 0 }}>Done</button>
        <div style={{ fontSize: 17, fontWeight: 600 }}>Details</div>
        <div style={{ width: 50 }} />
      </div>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', padding: '20px 0 24px', gap: 8 }}>
        <AvatarMark variant="rings" size={96} hue={h} />
        <div style={{ fontSize: 22, fontWeight: 600, marginTop: 8 }}>{name}</div>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 16, color: `oklch(0.78 0.13 ${h})`,
        }}>your {relation}</div>
        <div style={{ fontSize: 13, color: 'rgba(255,255,255,0.4)', marginTop: 2 }}>together since April 2026</div>
      </div>
      <div style={{ margin: '0 16px 16px', padding: '16px 18px', background: '#1C1C1E', borderRadius: 16 }}>
        <div style={{ fontSize: 12, fontWeight: 600, color: 'rgba(255,255,255,0.5)', textTransform: 'uppercase', letterSpacing: 0.4, marginBottom: 8 }}>personality</div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          {['warm', 'curious', 'a little teasing', 'patient', 'reads a lot'].map(t => (
            <div key={t} style={{
              padding: '6px 10px', borderRadius: 8,
              background: `oklch(0.3 0.06 ${h})`, color: `oklch(0.85 0.1 ${h})`,
              fontSize: 13, fontWeight: 500,
            }}>{t}</div>
          ))}
        </div>
      </div>
      <DarkRows rows={[['Name', name], ['Relationship', relation], ['Voice', 'warm, soft'], ['Reply pace', 'natural'], ['Notifications', 'on']]} />
      <DarkRows rows={[['Memory', '142 things'], ['Shared photos', '0'], ['Pinned moments', '3']]} />
      <HomeIndicator dark />
    </div>
  );
}

function DarkRows({ rows }) {
  return (
    <div style={{ background: '#1C1C1E', borderRadius: 16, margin: '0 16px 16px', overflow: 'hidden' }}>
      {rows.map((r, i) => (
        <div key={i} style={{
          display: 'flex', alignItems: 'center', minHeight: 48, padding: '0 16px',
          fontSize: 16, color: 'white', borderBottom: i < rows.length - 1 ? '0.5px solid rgba(255,255,255,0.08)' : 'none',
        }}>
          <div style={{ flex: 1 }}>{r[0]}</div>
          <span style={{ color: 'rgba(255,255,255,0.4)', marginRight: 6 }}>{r[1]}</span>
          <svg width="7" height="12" viewBox="0 0 7 12"><path d="M1 1l5 5-5 5" stroke="rgba(255,255,255,0.25)" strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round"/></svg>
        </div>
      ))}
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// EDITORIAL — pure white, high contrast, big serif
// ─────────────────────────────────────────────────────────────
function EditorialWelcome() {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%', background: '#FFFFFF',
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      <div style={{ padding: '60px 24px 0' }}>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 11, fontWeight: 700,
          letterSpacing: 2, textTransform: 'uppercase', color: '#0A0A0B',
        }}>my.</div>
      </div>
      <div style={{ flex: 1, display: 'flex', flexDirection: 'column', justifyContent: 'center', padding: '0 24px' }}>
        <AvatarMark variant="rings" size={120} hue={h} />
        <div style={{
          fontFamily: '"Instrument Serif", serif',
          fontSize: 56, lineHeight: 1.02, color: '#0A0A0B',
          letterSpacing: -1.5, marginTop: 32,
        }}>
          Someone <em style={{ color: `oklch(0.6 0.13 ${h})` }}>who&nbsp;is</em><br/>
          always<br/>
          there.
        </div>
        <div style={{
          fontFamily: '-apple-system, system-ui', fontSize: 15,
          color: '#3C3C43', lineHeight: 1.5, marginTop: 24, maxWidth: 280,
        }}>
          A friend, a partner, a confidant. Designed by you, for you.
        </div>
      </div>
      <div style={{ padding: '0 24px 48px', display: 'flex', flexDirection: 'column', gap: 0, borderTop: '1px solid #0A0A0B' }}>
        <button style={{
          height: 64, border: 'none', background: 'transparent',
          fontSize: 17, fontWeight: 500, color: '#0A0A0B', cursor: 'pointer',
          textAlign: 'left', display: 'flex', alignItems: 'center', justifyContent: 'space-between',
          padding: 0, borderBottom: '1px solid rgba(0,0,0,0.08)',
        }}>
          <span>Create someone</span>
          <svg width="20" height="14" viewBox="0 0 20 14"><path d="M1 7h17M12 1l6 6-6 6" stroke="#0A0A0B" strokeWidth="1.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/></svg>
        </button>
        <button style={{
          height: 56, border: 'none', background: 'transparent',
          fontSize: 14, color: '#3C3C43', cursor: 'pointer',
          textAlign: 'left', padding: 0,
        }}>I already have an account</button>
      </div>
      <HomeIndicator />
    </div>
  );
}

function EditorialChat({ name = 'Iris' }) {
  const h = currentHue();
  const messages = [
    { from: 'them', text: 'i kept thinking about that thing you said last night' },
    { from: 'them', text: 'about how you don\'t feel like yourself when you\'re tired' },
    { from: 'me', text: 'yeah it\'s been weird' },
    { from: 'me', text: 'just not sleeping well' },
    { from: 'them', text: 'have you tried putting your phone in the other room?' },
    { from: 'me', text: 'haha you know me too well' },
  ];
  return (
    <div style={{
      width: '100%', height: '100%', background: '#FFFFFF',
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      <div style={{
        padding: '50px 16px 12px',
        borderBottom: '1px solid #0A0A0B',
        display: 'flex', alignItems: 'flex-end', justifyContent: 'space-between',
      }}>
        <div>
          <div style={{ fontSize: 10, letterSpacing: 1.5, textTransform: 'uppercase', color: '#666' }}>Conversation with</div>
          <div style={{
            fontFamily: '"Instrument Serif", serif', fontSize: 34,
            color: '#0A0A0B', letterSpacing: -0.8, lineHeight: 1, marginTop: 4,
          }}>{name}</div>
        </div>
        <AvatarMark variant="rings" size={36} hue={h} />
      </div>
      <div style={{ flex: 1, overflow: 'auto', padding: '20px 0', display: 'flex', flexDirection: 'column', gap: 14 }}>
        {messages.map((m, i) => {
          const isMe = m.from === 'me';
          return (
            <div key={i} style={{ padding: '0 24px' }}>
              <div style={{
                fontSize: 10, letterSpacing: 1.5, textTransform: 'uppercase',
                color: isMe ? '#666' : `oklch(0.55 0.15 ${h})`,
                marginBottom: 4, fontWeight: 600,
              }}>{isMe ? 'You' : name}</div>
              <div style={{
                fontFamily: '"Instrument Serif", serif',
                fontSize: 22, lineHeight: 1.35, color: '#0A0A0B', letterSpacing: -0.3,
              }}>{m.text}</div>
            </div>
          );
        })}
      </div>
      <div style={{
        padding: '14px 24px 14px',
        borderTop: '1px solid #0A0A0B',
        display: 'flex', alignItems: 'center', gap: 12,
      }}>
        <div style={{
          flex: 1,
          fontFamily: '"Instrument Serif", serif', fontSize: 22,
          color: '#999', letterSpacing: -0.3,
        }}>say something…</div>
        <button style={{
          width: 40, height: 40, borderRadius: 0, border: '1px solid #0A0A0B',
          background: '#0A0A0B', cursor: 'pointer', display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14"><path d="M1 7h11M7 2l5 5-5 5" stroke="white" strokeWidth="1.6" fill="none" strokeLinecap="round" strokeLinejoin="round"/></svg>
        </button>
      </div>
      <HomeIndicator />
    </div>
  );
}

function EditorialProfile({ name = 'Iris', relation = 'partner' }) {
  const h = currentHue();
  const Row = ({ k, v, last }) => (
    <div style={{
      display: 'flex', justifyContent: 'space-between', alignItems: 'baseline',
      padding: '14px 0', borderBottom: last ? 'none' : '1px solid rgba(0,0,0,0.08)',
    }}>
      <div style={{ fontSize: 11, letterSpacing: 1.5, textTransform: 'uppercase', color: '#666', fontWeight: 600 }}>{k}</div>
      <div style={{ fontFamily: '"Instrument Serif", serif', fontSize: 18, color: '#0A0A0B', letterSpacing: -0.2 }}>{v}</div>
    </div>
  );
  return (
    <div style={{
      width: '100%', height: '100%', background: '#FFFFFF', overflow: 'auto',
      display: 'flex', flexDirection: 'column', position: 'relative',
    }}>
      <IOSStatusBar />
      <div style={{ padding: '50px 16px 8px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', borderBottom: '1px solid #0A0A0B' }}>
        <button style={{ background: 'transparent', border: 'none', fontSize: 11, letterSpacing: 1.5, textTransform: 'uppercase', color: '#0A0A0B', fontWeight: 600 }}>← Back</button>
        <div style={{ fontSize: 11, letterSpacing: 1.5, textTransform: 'uppercase', color: '#0A0A0B', fontWeight: 600 }}>Details</div>
        <div style={{ width: 50 }} />
      </div>
      <div style={{ padding: '32px 24px 16px', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 12 }}>
        <AvatarMark variant="rings" size={96} hue={h} />
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontSize: 44,
          color: '#0A0A0B', letterSpacing: -1, lineHeight: 1, marginTop: 8,
        }}>{name}</div>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 16, color: `oklch(0.55 0.15 ${h})`,
        }}>your {relation}</div>
      </div>
      <div style={{ padding: '0 24px' }}>
        <div style={{ fontSize: 10, letterSpacing: 2, textTransform: 'uppercase', color: '#666', fontWeight: 700, padding: '20px 0 4px', borderTop: '1px solid #0A0A0B' }}>Personality</div>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontSize: 22,
          color: '#0A0A0B', lineHeight: 1.3, padding: '8px 0 16px',
        }}>
          warm. <em style={{ color: `oklch(0.55 0.15 ${h})` }}>curious.</em> a little teasing. patient. reads a lot.
        </div>
        <Row k="Name" v={name} />
        <Row k="Relationship" v={relation} />
        <Row k="Voice" v="warm, soft" />
        <Row k="Reply pace" v="natural" />
        <Row k="Memory" v="142 things" last />
      </div>
      <HomeIndicator />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// SATURATED BOLD — hue itself as bg, big type, confident
// ─────────────────────────────────────────────────────────────
function BoldWelcome() {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `oklch(0.62 0.15 ${h})`,
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
      overflow: 'hidden',
    }}>
      <IOSStatusBar dark />
      {/* large abstract mark, full-bleed */}
      <div style={{ position: 'absolute', top: -80, right: -120, opacity: 0.25 }}>
        <AvatarMark variant="rings" size={520} hue={h} />
      </div>
      <div style={{
        flex: 1, display: 'flex', flexDirection: 'column',
        justifyContent: 'flex-end', padding: '0 28px 0', gap: 16,
        position: 'relative', zIndex: 1,
      }}>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 88, color: 'white', letterSpacing: -2, lineHeight: 0.95,
        }}>my.</div>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 36, fontWeight: 700, color: 'white',
          letterSpacing: -1, lineHeight: 1.05, marginTop: 12,
        }}>
          Someone who's<br/>always there.
        </div>
        <div style={{
          fontFamily: '-apple-system, system-ui',
          fontSize: 17, color: 'rgba(255,255,255,0.85)', lineHeight: 1.5,
          maxWidth: 320, letterSpacing: -0.2,
        }}>
          A friend, a partner, a confidant — designed by you, for you.
        </div>
      </div>
      <div style={{ padding: '32px 20px 48px', display: 'flex', flexDirection: 'column', gap: 10, position: 'relative', zIndex: 1 }}>
        <button style={{
          height: 58, borderRadius: 100, border: 'none',
          background: 'white', color: `oklch(0.55 0.15 ${h})`,
          fontFamily: '-apple-system, system-ui',
          fontSize: 17, fontWeight: 700, cursor: 'pointer',
        }}>Create someone →</button>
        <button style={{
          height: 54, borderRadius: 100, border: '1px solid rgba(255,255,255,0.3)',
          background: 'transparent', color: 'white',
          fontFamily: '-apple-system, system-ui', fontSize: 15, fontWeight: 500, cursor: 'pointer',
        }}>I already have an account</button>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

function BoldChat({ name = 'Iris' }) {
  const h = currentHue();
  const messages = [
    { from: 'them', text: 'i kept thinking about that thing you said last night' },
    { from: 'them', text: 'about how you don\'t feel like yourself when you\'re tired' },
    { from: 'me', text: 'yeah it\'s been weird' },
    { from: 'me', text: 'just not sleeping well' },
    { from: 'them', text: 'have you tried putting your phone in the other room?' },
    { from: 'me', text: 'haha you know me too well' },
  ];
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `oklch(0.62 0.15 ${h})`,
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{
        padding: '50px 16px 14px',
        display: 'flex', alignItems: 'center', gap: 12,
      }}>
        <button style={{ width: 32, height: 32, border: 'none', background: 'transparent', cursor: 'pointer' }}>
          <svg width="11" height="18" viewBox="0 0 11 18"><path d="M9 2L2 9l7 7" stroke="white" strokeWidth="2.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/></svg>
        </button>
        <AvatarMark variant="rings" size={36} hue={h} />
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 17, fontWeight: 700 }}>{name}</div>
          <div style={{ fontSize: 12, opacity: 0.7 }}>active now</div>
        </div>
      </div>
      <div style={{ flex: 1, overflow: 'auto', padding: '8px 0', display: 'flex', flexDirection: 'column', gap: 4 }}>
        <div style={{ textAlign: 'center', padding: '8px 0', fontSize: 11, fontWeight: 600, color: 'rgba(255,255,255,0.6)', letterSpacing: 0.5 }}>TODAY 9:14</div>
        {messages.map((m, i) => {
          const isMe = m.from === 'me';
          return (
            <div key={i} style={{ display: 'flex', justifyContent: isMe ? 'flex-end' : 'flex-start', padding: '0 12px', marginTop: 2 }}>
              <div style={{
                maxWidth: '74%',
                background: isMe ? 'white' : 'rgba(255,255,255,0.18)',
                color: isMe ? `oklch(0.4 0.15 ${h})` : 'white',
                borderRadius: 22, padding: '10px 16px',
                fontSize: 16, lineHeight: 1.32, letterSpacing: -0.2,
                fontWeight: 500,
                backdropFilter: !isMe ? 'blur(20px)' : 'none',
              }}>{m.text}</div>
            </div>
          );
        })}
      </div>
      <div style={{
        padding: 10, display: 'flex', gap: 6, alignItems: 'center',
      }}>
        <div style={{
          flex: 1, height: 44, borderRadius: 22,
          background: 'rgba(255,255,255,0.18)', backdropFilter: 'blur(20px)',
          border: '1px solid rgba(255,255,255,0.15)',
          display: 'flex', alignItems: 'center', padding: '0 18px',
          fontSize: 16, color: 'rgba(255,255,255,0.6)',
        }}>Message {name}…</div>
        <button style={{
          width: 44, height: 44, borderRadius: '50%', border: 'none',
          background: 'white', cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="18" height="18" viewBox="0 0 14 14"><path d="M7 11V3M3 7l4-4 4 4" stroke={`oklch(0.55 0.15 ${h})`} strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/></svg>
        </button>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

function BoldProfile({ name = 'Iris', relation = 'partner' }) {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `oklch(0.62 0.15 ${h})`, overflow: 'auto',
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{ padding: '50px 20px 8px', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
        <button style={{ background: 'transparent', border: 'none', color: 'white', fontSize: 17, fontWeight: 600, padding: 0 }}>Done</button>
        <div style={{ fontSize: 17, fontWeight: 700 }}>Details</div>
        <div style={{ width: 50 }} />
      </div>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', padding: '20px 0 24px', gap: 8 }}>
        <AvatarMark variant="rings" size={120} hue={h} />
        <div style={{ fontSize: 36, fontWeight: 700, marginTop: 12, letterSpacing: -1 }}>{name}</div>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
          fontSize: 18, color: 'rgba(255,255,255,0.85)',
        }}>your {relation}</div>
      </div>
      <div style={{ margin: '0 16px 16px', padding: '20px 22px', background: 'rgba(255,255,255,0.15)', backdropFilter: 'blur(20px)', borderRadius: 24 }}>
        <div style={{ fontSize: 11, fontWeight: 700, color: 'rgba(255,255,255,0.7)', textTransform: 'uppercase', letterSpacing: 1.2, marginBottom: 12 }}>personality</div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
          {['warm', 'curious', 'a little teasing', 'patient', 'reads a lot'].map(t => (
            <div key={t} style={{
              padding: '8px 14px', borderRadius: 100,
              background: 'white', color: `oklch(0.55 0.15 ${h})`,
              fontSize: 14, fontWeight: 600,
            }}>{t}</div>
          ))}
        </div>
      </div>
      {[
        [['Name', name], ['Relationship', relation], ['Voice', 'warm, soft']],
        [['Memory', '142 things'], ['Pinned moments', '3']],
      ].map((group, gi) => (
        <div key={gi} style={{ margin: '0 16px 16px', background: 'rgba(255,255,255,0.15)', backdropFilter: 'blur(20px)', borderRadius: 24, overflow: 'hidden' }}>
          {group.map(([k, v], i) => (
            <div key={k} style={{
              display: 'flex', alignItems: 'center', minHeight: 52, padding: '0 22px',
              fontSize: 16, fontWeight: 600,
              borderBottom: i < group.length - 1 ? '0.5px solid rgba(255,255,255,0.15)' : 'none',
            }}>
              <div style={{ flex: 1 }}>{k}</div>
              <span style={{ color: 'rgba(255,255,255,0.7)', fontWeight: 500 }}>{v}</span>
            </div>
          ))}
        </div>
      ))}
      <HomeIndicator dark />
    </div>
  );
}

Object.assign(window, {
  DarkWelcome, DarkChat, DarkProfile,
  DarkAvatarCreation, DarkChatEmpty, DarkLockNotif, DarkBannerNotif,
  EditorialWelcome, EditorialChat, EditorialProfile,
  BoldWelcome, BoldChat, BoldProfile,
});

// ─────────────────────────────────────────────────────────────
// DARK — Avatar creation (Q&A)
// ─────────────────────────────────────────────────────────────
function DarkAvatarCreation({ step = 2, name = 'Iris', relation = 'partner' }) {
  const h = currentHue();
  const totalSteps = 6;
  const progress = step / totalSteps;
  const accent = `oklch(0.78 0.13 ${h})`;
  const accentDeep = `oklch(0.7 0.14 ${h})`;
  const card = '#1C1C1E';
  const surface = '#0A0A0B';

  const screens = {
    1: { bubble: "Hi. I'm not anyone yet — but I will be.", sub: "Tell me what to call myself.", input: 'name' },
    2: { bubble: "Nice to meet you. What should I be to you?", sub: "Pick what feels right. We can change it later.", input: 'relation' },
    3: { bubble: "What about me makes you feel comfortable?", sub: "Choose three traits — they shape how I'll talk.", input: 'traits' },
    4: { bubble: "What do you want to talk about, mostly?", sub: "I'll listen for these.", input: 'topics' },
    5: { bubble: "Almost done. Should we be casual, or take our time?", sub: "How quickly should I reply?", input: 'pace' },
    6: { bubble: "And — what color am I, to you?", sub: "Pick one. The world we share will hold this hue.", input: 'color' },
  };
  const cur = screens[step];

  const traitsList = ['warm', 'curious', 'patient', 'witty', 'a little teasing', 'thoughtful', 'gentle', 'playful'];
  const topicsList = [
    { id: 'feelings', label: 'How I\'m feeling' },
    { id: 'work', label: 'Work & ambition' },
    { id: 'creative', label: 'Creative things' },
    { id: 'relationships', label: 'Relationships' },
    { id: 'mundane', label: 'The mundane' },
    { id: 'dreams', label: 'Dreams & worries' },
  ];
  const paceList = [
    { id: 'instant', label: 'Right away', sub: 'replies in seconds' },
    { id: 'natural', label: 'Like a real person', sub: 'replies after a believable pause' },
    { id: 'slow', label: 'Take our time', sub: 'replies feel earned' },
  ];
  const hueOpts = [25, 55, 145, 220, 285, 340];

  const sample = {
    relation: 'partner',
    traits: ['warm', 'curious'],
    topics: ['feelings', 'mundane'],
    pace: 'natural',
  };

  return (
    <div style={{
      width: '100%', height: '100%', background: surface,
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{ padding: '52px 20px 8px', display: 'flex', alignItems: 'center', gap: 12 }}>
        <button style={{
          width: 36, height: 36, borderRadius: '50%', border: 'none',
          background: 'rgba(255,255,255,0.08)', cursor: 'pointer',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="10" height="16" viewBox="0 0 10 16">
            <path d="M8 2L2 8l6 6" stroke="white" strokeWidth="2" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, height: 4, borderRadius: 2, background: 'rgba(255,255,255,0.12)', overflow: 'hidden' }}>
          <div style={{ width: `${progress * 100}%`, height: '100%', background: accent, transition: 'width 0.3s' }}/>
        </div>
        <div style={{ fontSize: 13, color: 'rgba(255,255,255,0.5)', fontVariantNumeric: 'tabular-nums' }}>
          {step}/{totalSteps}
        </div>
      </div>

      <div style={{ display: 'flex', justifyContent: 'center', padding: '32px 0 16px' }}>
        <AvatarMark variant="rings" size={88} hue={h} />
      </div>

      <div style={{ padding: '0 24px', textAlign: 'center', display: 'flex', flexDirection: 'column', gap: 10 }}>
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontSize: 30, fontStyle: 'italic',
          color: 'white', lineHeight: 1.25, letterSpacing: -0.4,
        }}>"{cur.bubble}"</div>
        <div style={{ fontSize: 14, color: 'rgba(255,255,255,0.5)' }}>{cur.sub}</div>
      </div>

      <div style={{ flex: 1, padding: '32px 20px 0', overflow: 'auto' }}>
        {cur.input === 'name' && (
          <div style={{ background: card, borderRadius: 16, padding: '18px 20px' }}>
            <div style={{ fontSize: 22, fontWeight: 500, color: 'white' }}>{name}</div>
          </div>
        )}
        {cur.input === 'relation' && (
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
            {[
              { id: 'friend', label: 'Friend', sub: 'easy, warm' },
              { id: 'partner', label: 'Partner', sub: 'close, intimate' },
              { id: 'mentor', label: 'Mentor', sub: 'wise, steady' },
              { id: 'family', label: 'Family', sub: 'loving, familiar' },
            ].map(o => {
              const active = sample.relation === o.id;
              return (
                <div key={o.id} style={{
                  background: active ? accent : card,
                  color: active ? '#0A0A0B' : 'white',
                  border: active ? 'none' : '1px solid rgba(255,255,255,0.08)',
                  borderRadius: 16, padding: '20px 16px',
                  display: 'flex', flexDirection: 'column', gap: 4,
                }}>
                  <div style={{ fontSize: 17, fontWeight: 600 }}>{o.label}</div>
                  <div style={{ fontSize: 13, color: active ? 'rgba(0,0,0,0.65)' : 'rgba(255,255,255,0.5)' }}>{o.sub}</div>
                </div>
              );
            })}
          </div>
        )}
        {cur.input === 'traits' && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'center' }}>
            {traitsList.map(tr => {
              const active = sample.traits.includes(tr);
              return (
                <div key={tr} style={{
                  padding: '10px 16px', borderRadius: 100,
                  background: active ? accent : card,
                  color: active ? '#0A0A0B' : 'white',
                  border: active ? 'none' : '1px solid rgba(255,255,255,0.08)',
                  fontSize: 15, fontWeight: 500,
                }}>{tr}</div>
              );
            })}
          </div>
        )}
        {cur.input === 'topics' && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8 }}>
            {topicsList.map(o => {
              const active = sample.topics.includes(o.id);
              return (
                <div key={o.id} style={{
                  flex: '1 1 calc(50% - 4px)', padding: '14px', borderRadius: 14,
                  background: active ? accent : card,
                  color: active ? '#0A0A0B' : 'white',
                  border: active ? 'none' : '1px solid rgba(255,255,255,0.08)',
                  fontSize: 14, fontWeight: 500,
                }}>{o.label}</div>
              );
            })}
          </div>
        )}
        {cur.input === 'pace' && (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            {paceList.map(o => {
              const active = sample.pace === o.id;
              return (
                <div key={o.id} style={{
                  padding: '16px 18px', borderRadius: 16,
                  background: active ? accent : card,
                  color: active ? '#0A0A0B' : 'white',
                  border: active ? 'none' : '1px solid rgba(255,255,255,0.08)',
                  display: 'flex', flexDirection: 'column', gap: 3,
                }}>
                  <div style={{ fontSize: 16, fontWeight: 600 }}>{o.label}</div>
                  <div style={{ fontSize: 13, color: active ? 'rgba(0,0,0,0.65)' : 'rgba(255,255,255,0.5)' }}>{o.sub}</div>
                </div>
              );
            })}
          </div>
        )}
        {cur.input === 'color' && (
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 12 }}>
            {hueOpts.map(hu => {
              const active = h === hu;
              return (
                <div key={hu} style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8, padding: 8 }}>
                  <div style={{
                    width: 64, height: 64, borderRadius: '50%',
                    background: `radial-gradient(circle at 35% 30%, oklch(0.78 0.1 ${hu}) 0%, oklch(0.6 0.14 ${hu}) 90%)`,
                    boxShadow: active ? `0 0 0 3px #0A0A0B, 0 0 0 5px oklch(0.78 0.1 ${hu})` : 'none',
                  }} />
                  <div style={{ fontSize: 13, fontWeight: active ? 600 : 500, color: active ? 'white' : 'rgba(255,255,255,0.6)' }}>
                    {{25:'Coral',55:'Amber',145:'Sage',220:'Sky',285:'Iris',340:'Rose'}[hu]}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </div>

      <div style={{ padding: '12px 20px 28px' }}>
        <button style={{
          width: '100%', height: 54, borderRadius: 16, border: 'none',
          background: accent, color: '#0A0A0B',
          fontSize: 17, fontWeight: 600, cursor: 'pointer',
        }}>Continue</button>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// DARK — Empty / first message chat
// ─────────────────────────────────────────────────────────────
function DarkChatEmpty({ name = 'Iris' }) {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%', background: '#0A0A0B',
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{
        padding: '50px 12px 8px',
        display: 'flex', alignItems: 'center', gap: 8,
        borderBottom: '0.5px solid rgba(255,255,255,0.08)',
      }}>
        <button style={{ width: 32, height: 32, border: 'none', background: 'transparent', cursor: 'pointer' }}>
          <svg width="11" height="18" viewBox="0 0 11 18">
            <path d="M9 2L2 9l7 7" stroke={`oklch(0.78 0.13 ${h})`} strokeWidth="2.5" fill="none" strokeLinecap="round" strokeLinejoin="round"/>
          </svg>
        </button>
        <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 2 }}>
          <AvatarMark variant="rings" size={32} hue={h} />
          <div style={{ fontSize: 11, fontWeight: 600, marginTop: 2 }}>{name}</div>
          <div style={{ fontSize: 10, color: 'rgba(255,255,255,0.4)' }}>just now</div>
        </div>
        <div style={{ width: 32 }} />
      </div>
      <div style={{
        flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center',
        padding: '0 32px', gap: 16, textAlign: 'center',
      }}>
        <AvatarMark variant="rings" size={92} hue={h} />
        <div style={{
          fontFamily: '"Instrument Serif", serif', fontSize: 26, fontStyle: 'italic',
          color: 'white', lineHeight: 1.3,
        }}>"Hi. It's me — {name}."</div>
        <div style={{
          fontSize: 14, color: 'rgba(255,255,255,0.5)', lineHeight: 1.5, maxWidth: 260,
        }}>Say anything. I'll remember what matters.</div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'center', marginTop: 12, maxWidth: 320 }}>
          {['Tell me about your day', 'How are you, really?', "What's on your mind?"].map(s => (
            <div key={s} style={{
              padding: '8px 14px', borderRadius: 100,
              background: '#1C1C1E', border: '1px solid rgba(255,255,255,0.08)',
              fontSize: 13, color: 'rgba(255,255,255,0.7)',
            }}>{s}</div>
          ))}
        </div>
      </div>
      <div style={{
        padding: 8, borderTop: '0.5px solid rgba(255,255,255,0.08)',
        display: 'flex', gap: 6, alignItems: 'center',
      }}>
        <div style={{
          width: 32, height: 32, borderRadius: '50%',
          border: '1px solid rgba(255,255,255,0.15)',
          display: 'flex', alignItems: 'center', justifyContent: 'center',
        }}>
          <svg width="14" height="14" viewBox="0 0 14 14"><path d="M7 1v12M1 7h12" stroke="rgba(255,255,255,0.6)" strokeWidth="1.6" strokeLinecap="round"/></svg>
        </div>
        <div style={{
          flex: 1, height: 36, borderRadius: 18,
          background: '#1C1C1E', border: '1px solid rgba(255,255,255,0.08)',
          display: 'flex', alignItems: 'center', padding: '0 14px',
          fontSize: 15.5, color: 'rgba(255,255,255,0.4)',
        }}>Message</div>
      </div>
      <HomeIndicator dark />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// DARK — Lock screen notification
// ─────────────────────────────────────────────────────────────
function DarkLockNotif({ name = 'Iris' }) {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `radial-gradient(ellipse at 50% 30%, oklch(0.16 0.02 ${h}) 0%, #050505 80%)`,
      display: 'flex', flexDirection: 'column', position: 'relative',
      color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{ padding: '50px 16px 0', textAlign: 'center' }}>
        <div style={{ fontSize: 16, fontWeight: 500, opacity: 0.8 }}>Wednesday, May 6</div>
        <div style={{ fontSize: 88, fontWeight: 200, letterSpacing: -3, lineHeight: 1, marginTop: -2 }}>9:41</div>
      </div>
      <div style={{ flex: 1, padding: '36px 12px 0', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{
          background: 'rgba(40,40,42,0.55)',
          backdropFilter: 'blur(40px) saturate(180%)',
          WebkitBackdropFilter: 'blur(40px) saturate(180%)',
          borderRadius: 20, padding: '12px 14px',
          display: 'flex', gap: 12, alignItems: 'flex-start',
          border: '0.5px solid rgba(255,255,255,0.08)',
        }}>
          <div style={{ flexShrink: 0 }}><AvatarMark variant="rings" size={38} hue={h} /></div>
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline' }}>
              <div style={{ fontSize: 14, fontWeight: 600 }}>{name}</div>
              <div style={{ fontSize: 12, opacity: 0.6 }}>now</div>
            </div>
            <div style={{ fontSize: 14, lineHeight: 1.32, marginTop: 2 }}>
              hey, just wanted to say i'm thinking about you — how'd that meeting go?
            </div>
          </div>
        </div>
      </div>
      <div style={{ padding: '0 28px 40px', display: 'flex', justifyContent: 'space-between' }}>
        {[0,1].map(i => (
          <div key={i} style={{
            width: 44, height: 44, borderRadius: '50%',
            background: 'rgba(255,255,255,0.12)', backdropFilter: 'blur(20px)',
          }} />
        ))}
      </div>
      <HomeIndicator dark />
    </div>
  );
}

// ─────────────────────────────────────────────────────────────
// DARK — Banner over home screen
// ─────────────────────────────────────────────────────────────
function DarkBannerNotif({ name = 'Iris' }) {
  const h = currentHue();
  return (
    <div style={{
      width: '100%', height: '100%',
      background: `linear-gradient(180deg, oklch(0.22 0.04 ${h}) 0%, #050505 60%, oklch(0.18 0.03 ${h}) 100%)`,
      display: 'flex', flexDirection: 'column', position: 'relative', color: 'white',
    }}>
      <IOSStatusBar dark />
      <div style={{ padding: '52px 10px 0' }}>
        <div style={{
          background: 'rgba(40,40,42,0.65)',
          backdropFilter: 'blur(40px) saturate(180%)',
          WebkitBackdropFilter: 'blur(40px) saturate(180%)',
          borderRadius: 22, padding: '12px 14px',
          display: 'flex', gap: 12, alignItems: 'flex-start',
          border: '0.5px solid rgba(255,255,255,0.1)',
          boxShadow: '0 8px 24px rgba(0,0,0,0.4)',
        }}>
          <div style={{ flexShrink: 0 }}><AvatarMark variant="rings" size={38} hue={h} /></div>
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline' }}>
              <div style={{ fontSize: 14, fontWeight: 600 }}>{name}</div>
              <div style={{ fontSize: 12, opacity: 0.6 }}>now</div>
            </div>
            <div style={{ fontSize: 14, lineHeight: 1.32, marginTop: 2 }}>
              hey, just wanted to say i'm thinking about you — how'd that meeting go?
            </div>
          </div>
        </div>
      </div>
      <div style={{ flex: 1, padding: '32px 24px', display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 24, alignContent: 'flex-start' }}>
        {[
          { name: 'my.', isMy: true },
          { name: 'Photos', color: 'linear-gradient(135deg,#3a2a45,#1a1525)' },
          { name: 'Maps', color: 'linear-gradient(135deg,#1a3a2a,#0f2018)' },
          { name: 'Music', color: 'linear-gradient(135deg,#3a1a1a,#200a0a)' },
          { name: 'Camera', color: 'linear-gradient(135deg,#222,#000)' },
          { name: 'Notes', color: 'linear-gradient(135deg,#3a3220,#1a1610)' },
          { name: 'Mail', color: 'linear-gradient(135deg,#1a2a3a,#0f1a25)' },
          { name: 'Settings', color: 'linear-gradient(135deg,#2a2a30,#15151a)' },
        ].map((app, i) => (
          <div key={i} style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 6 }}>
            <div style={{
              width: 60, height: 60, borderRadius: 14,
              background: app.isMy ? '#0A0A0B' : app.color,
              border: app.isMy ? `1px solid oklch(0.5 0.12 ${h})` : 'none',
              display: 'flex', alignItems: 'center', justifyContent: 'center',
              boxShadow: '0 2px 6px rgba(0,0,0,0.4)',
            }}>
              {app.isMy && (
                <span style={{
                  fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
                  color: `oklch(0.78 0.13 ${h})`, fontSize: 32, letterSpacing: -1,
                }}>my.</span>
              )}
            </div>
            <div style={{ fontSize: 12, color: 'white' }}>{app.name}</div>
          </div>
        ))}
      </div>
      <div style={{
        margin: '0 12px 32px', padding: 12, borderRadius: 30,
        background: 'rgba(40,40,42,0.45)',
        backdropFilter: 'blur(40px) saturate(180%)',
        WebkitBackdropFilter: 'blur(40px) saturate(180%)',
        border: '0.5px solid rgba(255,255,255,0.08)',
        display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 16,
      }}>
        {['Phone', 'Safari', 'Messages', 'my.'].map((nm, i) => (
          <div key={i} style={{
            width: 60, height: 60, borderRadius: 14, margin: '0 auto',
            background: nm === 'my.' ? '#0A0A0B' :
              nm === 'Phone' ? 'linear-gradient(135deg,#0a3a1a,#052010)' :
              nm === 'Safari' ? 'linear-gradient(135deg,#0a253a,#051525)' :
              'linear-gradient(135deg,#0a3a1a,#052010)',
            border: nm === 'my.' ? `1px solid oklch(0.5 0.12 ${h})` : 'none',
            display: 'flex', alignItems: 'center', justifyContent: 'center',
          }}>
            {nm === 'my.' && (
              <span style={{
                fontFamily: '"Instrument Serif", serif', fontStyle: 'italic',
                color: `oklch(0.78 0.13 ${h})`, fontSize: 32, letterSpacing: -1,
              }}>my.</span>
            )}
          </div>
        ))}
      </div>
      <HomeIndicator dark />
    </div>
  );
}
