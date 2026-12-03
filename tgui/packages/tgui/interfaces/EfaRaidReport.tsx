import React from 'react';

import { useBackend } from '../backend';
import { Box, LabeledList, NoticeBox, Section, Stack } from '../components';
import { Window } from '../layouts';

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
      <Window title="EFA · Итоги рейда" width={480} height={300}>
        <Window.Content>
          <Section>Отчёт о рейде недоступен.</Section>
        </Window.Content>
      </Window>
    );
  }

  const isSuccess = report.outcome === 'extracted';

  return (
    <Window
      title={`EFA · Итоги рейда #${report.raid_id}`}
      width={520}
      height={540}
    >
      <Window.Content scrollable>
        <Stack vertical>
          <Stack.Item>
            {isSuccess ? (
              <NoticeBox success>
                <b>{report.outcome_label}</b> · {report.map_name}
              </NoticeBox>
            ) : (
              <NoticeBox danger>
                <b>{report.outcome_label}</b> · {report.map_name}
              </NoticeBox>
            )}
          </Stack.Item>

          {!isSuccess && (
            <Stack.Item>
              <Section title="Сведения о гибели">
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
              </Section>
            </Stack.Item>
          )}

          <Stack.Item>
            <Section title="Статистика боя">
              <LabeledList>
                <LabeledList.Item label="Время в рейде">
                  {formatDuration(report.duration_seconds)}
                </LabeledList.Item>
                <LabeledList.Item label="Личные убийства">
                  {report.kills}
                </LabeledList.Item>
                <LabeledList.Item label="Точность">
                  {report.accuracy_text}
                </LabeledList.Item>
                <LabeledList.Item label="Нанесённый урон">
                  {report.damage_dealt}
                </LabeledList.Item>
                <LabeledList.Item label="Потеря крови">
                  {report.blood_lost} мл
                </LabeledList.Item>
                <LabeledList.Item label="Восстановлено здоровья">
                  {report.health_restored}
                </LabeledList.Item>
              </LabeledList>
            </Section>
          </Stack.Item>

          <Stack.Item>
            <Section title="Имущество и находки">
              <LabeledList>
                <LabeledList.Item label="Вынесено (барахолка)">
                  {report.extracted_items?.length
                    ? report.extracted_items.join(', ')
                    : 'Нет новых находок'}
                </LabeledList.Item>
                {report.secure_saved_items?.length > 0 && (
                  <LabeledList.Item label="Спасено в 2×2 (без барахолки)">
                    {report.secure_saved_items.join(', ')}
                  </LabeledList.Item>
                )}
                {report.lost_items?.length > 0 && (
                  <LabeledList.Item label="Потеряно в рейде">
                    <Box color="#feb2b2">{report.lost_items.join(', ')}</Box>
                  </LabeledList.Item>
                )}
                {report.extracted_quest_items?.length > 0 && (
                  <LabeledList.Item label="Квестовые вынесены">
                    <Box color="#9ae6b4">
                      {report.extracted_quest_items.join(', ')}
                    </Box>
                  </LabeledList.Item>
                )}
                {report.lost_quest_items?.length > 0 && (
                  <LabeledList.Item label="Квестовые потеряны">
                    <Box color="#feb2b2">
                      {report.lost_quest_items.join(', ')}
                    </Box>
                  </LabeledList.Item>
                )}
              </LabeledList>
            </Section>
          </Stack.Item>
        </Stack>
      </Window.Content>
    </Window>
  );
};
