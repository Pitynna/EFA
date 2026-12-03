import React from 'react';

import { useBackend } from '../backend';
import { Box, LabeledList } from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftCardStyle, eftPanelStyle } from './efaTheme';

type RaidReport = {
  raid_id: number;
  map_name: string;
  outcome: 'extracted' | 'died' | 'timeout' | string;
  outcome_label: string;
  duration_seconds: number;
  kills: number;
  blood_lost: number;
  shots_fired: number;
  shots_hit: number;
  accuracy_text: string;
  health_restored: number;
  damage_dealt: number;
  death_reason: string | null;
  killer_name: string | null;
  killer_ammo: string | null;
  extracted_items: string[];
  secure_saved_items: string[];
  lost_items: string[];
  extracted_quest_items: string[];
  lost_quest_items: string[];
};

type EfaRaidReportData = {
  report: RaidReport | null;
};

const formatDuration = (secs: number): string => {
  const mins = Math.floor(secs / 60);
  const rem = secs % 60;
  return `${mins} мин ${rem < 10 ? '0' : ''}${rem} сек`;
};

export const EfaRaidReport = () => {
  const { data } = useBackend<EfaRaidReportData>();
  const { report } = data;

  if (!report) {
    return (
      <Window title="EFA · Итоги рейда" width={520} height={320}>
        <Window.Content
          style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
        >
          <div style={eftPanelStyle()}>Отчёт о рейде недоступен.</div>
        </Window.Content>
      </Window>
    );
  }

  const isSuccess = report.outcome === 'extracted';
  const statusColor = isSuccess ? EFT.olive : EFT.danger;
  const statusBg = isSuccess ? EFT.oliveBg : EFT.dangerBg;

  return (
    <Window
      title={`EFA · Итоги рейда #${report.raid_id}`}
      width={560}
      height={580}
    >
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
      >
        {/* Banner */}
        <div
          style={{
            backgroundColor: statusBg,
            border: `1px solid ${statusColor}`,
            borderLeft: `4px solid ${statusColor}`,
            borderRadius: '3px',
            padding: '12px 14px',
            marginBottom: '12px',
          }}
        >
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
            }}
          >
            <div>
              <div
                style={{
                  fontSize: '18px',
                  fontWeight: 700,
                  letterSpacing: '0.6px',
                  color: statusColor,
                  textTransform: 'uppercase',
                }}
              >
                {report.outcome_label}
              </div>
              <div
                style={{
                  fontSize: '12px',
                  color: EFT.textMuted,
                  marginTop: '2px',
                }}
              >
                Локация: {report.map_name} · Длительность:{' '}
                {formatDuration(report.duration_seconds)}
              </div>
            </div>
            <span style={eftBadgeStyle(statusColor, EFT.bg)}>
              {isSuccess ? 'ВЫЖИЛ' : 'ПОГИБ'}
            </span>
          </div>
        </div>

        {/* Death Details */}
        {!isSuccess && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.danger,
            })}
          >
            <div
              style={{
                fontSize: '11px',
                fontWeight: 700,
                letterSpacing: '0.8px',
                color: EFT.danger,
                textTransform: 'uppercase',
                marginBottom: '8px',
              }}
            >
              Сведения о гибели
            </div>
            <LabeledList>
              <LabeledList.Item label="Причина">
                {report.death_reason || 'Неизвестно'}
              </LabeledList.Item>
              {report.killer_name && (
                <LabeledList.Item label="Убийца">
                  {report.killer_name}
                </LabeledList.Item>
              )}
              {report.killer_ammo && (
                <LabeledList.Item label="Патрон">
                  {report.killer_ammo}
                </LabeledList.Item>
              )}
            </LabeledList>
          </div>
        )}

        {/* Combat Metrics Grid */}
        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.8px',
              color: EFT.gold,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '4px',
            }}
          >
            Боевая сводка
          </div>
          <div style={{ display: 'flex', flexWrap: 'wrap' }}>
            {[
              { label: 'Личные убийства', val: `${report.kills}` },
              { label: 'Нанесённый урон', val: `${report.damage_dealt}` },
              { label: 'Точность', val: report.accuracy_text },
              { label: 'Потеря крови', val: `${report.blood_lost} мл` },
              { label: 'Вылечено ОЗ', val: `${report.health_restored}` },
              {
                label: 'Время в рейде',
                val: formatDuration(report.duration_seconds),
              },
            ].map((m, idx) => (
              <div
                key={idx}
                style={eftCardStyle(false, EFT.borderBright, {
                  width: '47%',
                  marginRight: idx % 2 === 0 ? '4%' : '0',
                  marginBottom: '6px',
                  boxSizing: 'border-box',
                })}
              >
                <div style={{ fontSize: '10px', color: EFT.textMuted }}>
                  {m.label}
                </div>
                <div
                  style={{
                    fontSize: '14px',
                    fontWeight: 700,
                    color: EFT.text,
                    marginTop: '2px',
                  }}
                >
                  {m.val}
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Loot & Quest Outcomes */}
        <div style={eftPanelStyle()}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.8px',
              color: EFT.textMuted,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '4px',
            }}
          >
            Имущество и находки
          </div>
          <LabeledList>
            <LabeledList.Item label="Вынесено (★ барахолка)">
              {report.extracted_items?.length ? (
                <Box color={EFT.olive}>{report.extracted_items.join(', ')}</Box>
              ) : (
                <Box color={EFT.textDim}>Нет новых находок</Box>
              )}
            </LabeledList.Item>
            {report.secure_saved_items?.length > 0 && (
              <LabeledList.Item label="Спасено в 2×2">
                <Box color={EFT.gold}>
                  {report.secure_saved_items.join(', ')}
                </Box>
              </LabeledList.Item>
            )}
            {report.lost_items?.length > 0 && (
              <LabeledList.Item label="Потеряно">
                <Box color={EFT.danger}>{report.lost_items.join(', ')}</Box>
              </LabeledList.Item>
            )}
            {report.extracted_quest_items?.length > 0 && (
              <LabeledList.Item label="Квестовые вынесены">
                <Box color={EFT.olive}>
                  {report.extracted_quest_items.join(', ')}
                </Box>
              </LabeledList.Item>
            )}
            {report.lost_quest_items?.length > 0 && (
              <LabeledList.Item label="Квестовые потеряны">
                <Box color={EFT.danger}>
                  {report.lost_quest_items.join(', ')}
                </Box>
              </LabeledList.Item>
            )}
          </LabeledList>
        </div>
      </Window.Content>
    </Window>
  );
};
