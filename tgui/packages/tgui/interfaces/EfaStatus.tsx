import { BooleanLike } from 'common/react';
import React from 'react';

import { useBackend } from '../backend';
import { Button, ProgressBar } from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftCardStyle, eftPanelStyle } from './efaTheme';

type BodyZone = {
  id: string;
  name: string;
  hp: number;
  max_hp: number;
  fractured: BooleanLike;
  bleeding: BooleanLike;
  internal_bleeding: BooleanLike;
};

type EfaStatusData = {
  total_hp: number;
  max_total_hp: number;
  blood_ml: number;
  max_blood_ml: number;
  hand_stamina: number;
  leg_stamina: number;
  selected_target_zone: string;
  aiming: BooleanLike;
  can_aim: BooleanLike;
  quiet_walk: BooleanLike;
  prone: BooleanLike;
  at_home: BooleanLike;
  active_med_action: string;
  medkit_resource: number;
  splint_count: number;
  last_message: string | null;
  zones: BodyZone[];
};

const staminaColor = (val: number): string => {
  if (val <= 25) return 'bad';
  if (val <= 55) return 'average';
  return 'good';
};

export const EfaStatus = () => {
  const { act, data } = useBackend<EfaStatusData>();
  const {
    total_hp,
    max_total_hp,
    blood_ml,
    max_blood_ml,
    hand_stamina,
    leg_stamina,
    selected_target_zone,
    aiming,
    can_aim,
    quiet_walk,
    prone,
    at_home,
    active_med_action,
    medkit_resource,
    splint_count,
    last_message,
    zones = [],
  } = data;

  return (
    <Window title="EFA · Здоровье и выносливость" width={490} height={620}>
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
      >
        {last_message && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.gold,
              fontSize: '12px',
            })}
          >
            {last_message}
          </div>
        )}

        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              display: 'flex',
              justifyContent: 'space-between',
              alignItems: 'center',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '4px',
            }}
          >
            <span
              style={{
                fontSize: '11px',
                fontWeight: 700,
                letterSpacing: '0.7px',
                color: EFT.gold,
                textTransform: 'uppercase',
              }}
            >
              Состояние организма
            </span>
            <span style={{ fontSize: '11px', color: EFT.danger }}>
              Кровь: <b>{blood_ml}</b>/{max_blood_ml} мл
            </span>
          </div>

          <div style={{ marginBottom: '7px' }}>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Общее здоровье: <b>{total_hp}</b> / {max_total_hp}
            </div>
            <ProgressBar
              value={total_hp}
              maxValue={max_total_hp || 1}
              color={staminaColor(
                Math.round((total_hp / (max_total_hp || 1)) * 100),
              )}
            />
          </div>

          <div style={{ marginBottom: '7px' }}>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Выносливость рук: <b>{hand_stamina}%</b>
            </div>
            <ProgressBar
              value={hand_stamina}
              maxValue={100}
              color={staminaColor(hand_stamina)}
            />
          </div>

          <div style={{ marginBottom: '8px' }}>
            <div style={{ fontSize: '12px', marginBottom: '3px' }}>
              Выносливость ног: <b>{leg_stamina}%</b>
            </div>
            <ProgressBar
              value={leg_stamina}
              maxValue={100}
              color={staminaColor(leg_stamina)}
            />
          </div>

          <div style={{ fontSize: '11px', color: EFT.textMuted }}>
            Аптечка: <b style={{ color: EFT.text }}>{medkit_resource}</b> ·
            Шины: <b style={{ color: EFT.text }}>{splint_count}</b>
          </div>
        </div>

        <div style={eftPanelStyle({ marginBottom: '10px' })}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.textMuted,
              textTransform: 'uppercase',
              marginBottom: '8px',
            }}
          >
            Стойка и действия
          </div>
          <div>
            <Button
              content={aiming ? 'Прицел: ВКЛ' : 'Прицел: ВЫКЛ'}
              selected={!!aiming}
              disabled={!can_aim}
              mr={0.5}
              mb={0.5}
              onClick={() => act('toggle_aim')}
            />
            <Button
              content={quiet_walk ? 'Тихий шаг: ВКЛ' : 'Тихий шаг: ВЫКЛ'}
              selected={!!quiet_walk}
              mr={0.5}
              mb={0.5}
              onClick={() => act('toggle_quiet')}
            />
            <Button
              content={prone ? 'Положение: Лёжа' : 'Положение: Стоя'}
              selected={!!prone}
              mr={0.5}
              mb={0.5}
              onClick={() => act('toggle_prone')}
            />
            {!!at_home && (
              <Button
                content="Полное лечение дома"
                color="good"
                mr={0.5}
                mb={0.5}
                onClick={() => act('home_heal')}
              />
            )}
            {active_med_action !== 'none' && (
              <Button
                content="Прервать лечение"
                color="bad"
                mb={0.5}
                onClick={() => act('interrupt_med')}
              />
            )}
          </div>
        </div>

        <div style={eftPanelStyle()}>
          <div
            style={{
              fontSize: '11px',
              fontWeight: 700,
              letterSpacing: '0.7px',
              color: EFT.textMuted,
              textTransform: 'uppercase',
              marginBottom: '8px',
              borderBottom: `1px solid ${EFT.border}`,
              paddingBottom: '4px',
            }}
          >
            Зоны тела (клик — выбор цели)
          </div>
          {zones.map((z) => {
            const isTarget = selected_target_zone === z.id;
            const pct = Math.round((z.hp / (z.max_hp || 1)) * 100);
            const hasDebuff =
              !!z.fractured || !!z.bleeding || !!z.internal_bleeding;
            return (
              <div
                key={z.id}
                style={eftCardStyle(
                  isTarget,
                  hasDebuff ? EFT.danger : isTarget ? EFT.gold : EFT.olive,
                  { marginBottom: '6px' },
                )}
              >
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    marginBottom: '5px',
                  }}
                >
                  <Button
                    content={`${z.name}: ${z.hp}/${z.max_hp}`}
                    selected={isTarget}
                    onClick={() => act('select_zone', { zone: z.id })}
                  />
                  <div>
                    <Button
                      content="Аптечка"
                      disabled={z.hp >= z.max_hp && !z.bleeding}
                      mr={0.5}
                      onClick={() => act('heal_zone', { zone: z.id })}
                    />
                    <Button
                      content="Шина"
                      disabled={!z.fractured}
                      onClick={() => act('splint_zone', { zone: z.id })}
                    />
                  </div>
                </div>
                <ProgressBar
                  value={z.hp}
                  maxValue={z.max_hp || 1}
                  color={staminaColor(pct)}
                />
                {hasDebuff && (
                  <div style={{ marginTop: '5px' }}>
                    {!!z.fractured && (
                      <span style={eftBadgeStyle(EFT.danger, EFT.dangerBg)}>
                        ПЕРЕЛОМ
                      </span>
                    )}
                    {!!z.bleeding && (
                      <span style={eftBadgeStyle(EFT.danger, EFT.dangerBg)}>
                        КРОВОТЕЧЕНИЕ
                      </span>
                    )}
                    {!!z.internal_bleeding && (
                      <span style={eftBadgeStyle(EFT.danger, EFT.dangerBg)}>
                        ВНУТРЕННЕЕ КРОВОТЕЧЕНИЕ
                      </span>
                    )}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </Window.Content>
    </Window>
  );
};
