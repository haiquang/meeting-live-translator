import React, { useMemo, useState } from 'react';
import { Briefcase, Check, Search } from 'lucide-react';
import {
  DOMAIN_CATEGORIES,
  domainLocalizedDisplayName,
  domainLocalizedShortLabel,
  resolveTranslationDomain,
  searchTranslationDomains,
} from '../models/domains';
import { AppLanguageCode } from '../models/appLanguage';

interface Props {
  selectedDomainID: string;
  uiLanguage: AppLanguageCode;
  t: (vi: string, en: string) => string;
  onSelect: (domainID: string) => void;
}

export const DomainPickerPopover: React.FC<Props> = ({
  selectedDomainID,
  uiLanguage,
  t,
  onSelect,
}) => {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState('');

  const currentDomain = useMemo(
    () => resolveTranslationDomain(selectedDomainID),
    [selectedDomainID]
  );

  const grouped = useMemo(() => {
    const matches = searchTranslationDomains(query);
    return DOMAIN_CATEGORIES.map((category) => ({
      category,
      items: matches.filter((d) => d.category === category),
    })).filter((g) => g.items.length > 0);
  }, [query]);

  return (
    <div className="popover-anchor">
      <button
        type="button"
        className="ctrl-btn"
        onClick={() => setOpen((v) => !v)}
        title={domainLocalizedDisplayName(currentDomain, uiLanguage)}
      >
        <Briefcase size={13} />
        <span>{domainLocalizedShortLabel(currentDomain, uiLanguage)}</span>
      </button>

      {open && (
        <>
          <div
            style={{ position: 'fixed', inset: 0, zIndex: 55 }}
            onClick={() => setOpen(false)}
          />
          <div className="domain-popover">
            <div style={{ padding: '10px 10px 8px', borderBottom: '1px solid var(--border-subtle)' }}>
              <div style={{ fontWeight: 600, fontSize: 12, marginBottom: 6 }}>
                {t('Chọn chuyên ngành dịch', 'Select Translation Domain')}
              </div>
              <div style={{ position: 'relative' }}>
                <Search
                  size={13}
                  style={{
                    position: 'absolute',
                    left: 8,
                    top: '50%',
                    transform: 'translateY(-50%)',
                    color: 'var(--text-muted)',
                  }}
                />
                <input
                  type="text"
                  autoFocus
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  placeholder={t(
                    'Tìm chuyên ngành (VD: IT, Y tế, Tài chính...)',
                    'Search domain (e.g. IT, Medical, Finance...)'
                  )}
                  className="field-input"
                  style={{ paddingLeft: 26, height: 30 }}
                />
              </div>
            </div>

            <div style={{ overflowY: 'auto', padding: '6px 8px', display: 'flex', flexDirection: 'column', gap: 10 }}>
              {grouped.length === 0 ? (
                <div style={{ padding: 14, textAlign: 'center', color: 'var(--text-muted)' }}>
                  {t('Không tìm thấy chuyên ngành phù hợp', 'No matching domain found')}
                </div>
              ) : (
                grouped.map(({ category, items }) => (
                  <div key={category} style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
                    <div
                      style={{
                        fontSize: 10.5,
                        fontWeight: 700,
                        textTransform: 'uppercase',
                        color: 'var(--text-muted)',
                        padding: '2px 6px',
                      }}
                    >
                      {category}
                    </div>
                    {items.map((domain) => {
                      const active = domain.id === currentDomain.id;
                      return (
                        <button
                          key={domain.id}
                          type="button"
                          onClick={() => {
                            onSelect(domain.id);
                            setOpen(false);
                          }}
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            gap: 8,
                            width: '100%',
                            textAlign: 'left',
                            padding: '6px 8px',
                            borderRadius: 6,
                            border: '1px solid transparent',
                            background: active ? 'rgba(94, 124, 255, 0.18)' : 'transparent',
                            borderColor: active ? 'rgba(94, 124, 255, 0.45)' : 'transparent',
                            cursor: 'pointer',
                          }}
                        >
                          <span style={{ fontSize: 12.5 }}>
                            {domainLocalizedDisplayName(domain, uiLanguage)}
                          </span>
                          {active && <Check size={13} color="#818cf8" />}
                        </button>
                      );
                    })}
                  </div>
                ))
              )}
            </div>
          </div>
        </>
      )}
    </div>
  );
};
