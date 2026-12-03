import type { CSSProperties } from 'react';

export const EFT = {
  bg: '#0b0e13',
  panel: '#131820',
  card: '#19202a',
  cardHover: '#202937',
  gridCell: '#0f131a',
  gridLine: '#202834',
  border: '#273140',
  borderBright: '#3c4b61',
  gold: '#d4b15f',
  goldBg: 'rgba(212, 177, 95, 0.14)',
  olive: '#5d8d61',
  oliveBg: 'rgba(93, 141, 97, 0.18)',
  danger: '#c95353',
  dangerBg: 'rgba(201, 83, 83, 0.16)',
  info: '#5a94c7',
  text: '#e6ecf4',
  textMuted: '#8d9bae',
  textDim: '#5c6878',
} as const;

export const eftPanelStyle = (extra?: CSSProperties): CSSProperties => ({
  backgroundColor: EFT.panel,
  border: `1px solid ${EFT.border}`,
  borderRadius: '3px',
  padding: '10px',
  ...extra,
});

export const eftCardStyle = (
  selected = false,
  accentColor?: string,
  extra?: CSSProperties,
): CSSProperties => ({
  backgroundColor: selected ? '#232e3d' : EFT.card,
  border: selected ? `1px solid ${EFT.gold}` : `1px solid ${EFT.border}`,
  borderLeft: accentColor
    ? `3px solid ${accentColor}`
    : selected
      ? `3px solid ${EFT.gold}`
      : `1px solid ${EFT.border}`,
  borderRadius: '2px',
  padding: '7px 9px',
  ...extra,
});

export const eftBadgeStyle = (
  color: string,
  bg: string,
  extra?: CSSProperties,
): CSSProperties => ({
  display: 'inline-block',
  padding: '1px 6px',
  marginRight: '6px',
  borderRadius: '2px',
  fontSize: '10px',
  fontWeight: 700,
  letterSpacing: '0.4px',
  textTransform: 'uppercase',
  color,
  backgroundColor: bg,
  border: `1px solid ${color}`,
  ...extra,
});

export const eftCategoryColor = (category: string): string => {
  switch (category) {
    case 'weapon':
      return '#6889b0';
    case 'mod':
      return '#4d96a9';
    case 'armor':
      return '#5e8c61';
    case 'backpack':
      return '#6d8a55';
    case 'rig':
      return '#9c8351';
    case 'secure':
      return '#d4b15f';
    case 'medical':
      return '#c45b5b';
    case 'fuel':
      return '#c77c3c';
    case 'key':
      return '#d4b15f';
    default:
      return '#758599';
  }
};

export const eftCategoryLabel = (category: string): string => {
  switch (category) {
    case 'weapon':
      return 'ОРУЖИЕ';
    case 'mod':
      return 'МОДУЛЬ';
    case 'armor':
      return 'БРОНЯ';
    case 'backpack':
      return 'РЮКЗАК';
    case 'rig':
      return 'РАЗГРУЗКА';
    case 'secure':
      return 'ПОДСУМОК';
    case 'medical':
      return 'МЕД';
    case 'fuel':
      return 'ТОПЛИВО';
    case 'key':
      return 'КЛЮЧ';
    default:
      return 'ЛУТ';
  }
};
