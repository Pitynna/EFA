import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, Input, NoticeBox, ProgressBar } from '../components';
import { Window } from '../layouts';
import { EFT, eftBadgeStyle, eftCardStyle, eftPanelStyle } from './efaTheme';

type QuestRow = {
  id: string;
  title: string;
  full_dialogue: string;
  brief: string;
  status: 'available' | 'accepted' | 'completed';
  progress_count: number;
  target_count: number;
  can_turn_in: BooleanLike;
  reward_rubles: number;
};

type ShopOffer = {
  id: string;
  name: string;
  price: number;
  unlocked: BooleanLike;
};

type SkillRow = {
  skill_id: string;
  is_field_skill: BooleanLike;
  level: number;
  xp: number;
  level_cost: number;
};

type DirectMessage = {
  id: number;
  sender_ckey: string;
  sender_name: string;
  recipient_ckey: string;
  body: string;
  is_read: BooleanLike;
  created_at: string;
  expires_at: string;
};

type InsurancePolicy = {
  id: number;
  item_id: number;
  type_id: string;
  name: string;
  quantity: number;
  status: string;
  return_ready_at: string;
  claim_expires_at: string;
};

type FleaListing = {
  id: number;
  seller_mercenary_id: number;
  seller_name: string;
  item_id: number;
  type_id: string;
  name: string;
  quantity: number;
  price: number;
  duration_hours: number;
  expires_at: string;
};

type DailyQuest = {
  id: number;
  daily_key: string;
  title: string;
  target_count: number;
  progress_count: number;
  reward_rubles: number;
  status: string;
  expires_at: string;
};

type StashOpItem = {
  id: number;
  name: string;
  type_id: string;
  flea_eligible: BooleanLike;
  quantity: number;
};

type EfaTraderData = {
  rubles: number;
  mercenary_id: number;
  flea_unlocked: BooleanLike;
  quests: QuestRow[];
  offers: ShopOffer[];
  skills: SkillRow[];
  direct_messages: DirectMessage[];
  insurance_policies: InsurancePolicy[];
  flea_listings: FleaListing[];
  daily_quests: DailyQuest[];
  stash_items: StashOpItem[];
  self_ckey: string;
  last_message: string | null;
  last_error: string | null;
};

const SKILL_NAMES: Record<string, string> = {
  strength: 'Сила (полевой)',
  endurance: 'Выносливость (полевой)',
  search: 'Поиск добычи (полевой)',
  medicine: 'Медицина (полевой)',
  charisma: 'Харизма (домашний)',
  hideout_mgmt: 'Управление убежищем (домашний)',
  crafting: 'Производство (домашний)',
};

const TABS: {
  id:
    | 'quests'
    | 'dailies'
    | 'shop'
    | 'insurance'
    | 'flea'
    | 'skills'
    | 'messages';
  label: string;
}[] = [
  { id: 'quests', label: 'Задания' },
  { id: 'dailies', label: 'Ежедневки' },
  { id: 'shop', label: 'Завхоз' },
  { id: 'insurance', label: 'Страховка' },
  { id: 'flea', label: 'Барахолка' },
  { id: 'skills', label: 'Навыки' },
  { id: 'messages', label: 'Чат' },
];

export const EfaTrader = () => {
  const { act, data } = useBackend<EfaTraderData>();
  const {
    rubles = 0,
    mercenary_id = 0,
    flea_unlocked,
    quests = [],
    offers = [],
    skills = [],
    direct_messages = [],
    insurance_policies = [],
    flea_listings = [],
    daily_quests = [],
    stash_items = [],
    self_ckey = '',
    last_message,
    last_error,
  } = data;

  const [tab, setTab] = useState<
    'quests' | 'dailies' | 'shop' | 'insurance' | 'flea' | 'skills' | 'messages'
  >('quests');
  const [recipientCkey, setRecipientCkey] = useState<string>('');
  const [msgBody, setMsgBody] = useState<string>('');
  const [fleaPrice, setFleaPrice] = useState<string>('12000');
  const [fleaHours, setFleaHours] = useState<number>(24);

  return (
    <Window
      title="EFA · Ноутбук связи: Завхоз, страховка и барахолка"
      width={740}
      height={620}
    >
      <Window.Content
        scrollable
        style={{ backgroundColor: EFT.bg, color: EFT.text, padding: '12px' }}
      >
        {/* Top Navigation + Wallet */}
        <div
          style={eftPanelStyle({
            marginBottom: '10px',
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
          })}
        >
          <div>
            {TABS.map((t) => (
              <Button
                key={t.id}
                content={
                  t.id === 'messages'
                    ? `${t.label} (${direct_messages.length})`
                    : t.label
                }
                selected={tab === t.id}
                mr={0.5}
                mb={0.25}
                onClick={() => setTab(t.id)}
              />
            ))}
          </div>
          <span
            style={{
              fontSize: '14px',
              fontWeight: 700,
              color: EFT.gold,
              whiteSpace: 'nowrap',
            }}
          >
            {rubles.toLocaleString('ru-RU')} ₽
          </span>
        </div>

        {last_error && (
          <div style={{ marginBottom: '10px' }}>
            <NoticeBox danger>{last_error}</NoticeBox>
          </div>
        )}
        {!last_error && last_message && (
          <div
            style={eftPanelStyle({
              marginBottom: '10px',
              borderColor: EFT.olive,
              color: EFT.text,
              fontSize: '12px',
            })}
          >
            {last_message}
          </div>
        )}

        {tab === 'quests' && (
          <div>
            {quests.map((q) => (
              <div
                key={q.id}
                style={eftPanelStyle({
                  marginBottom: '10px',
                  borderLeft: `3px solid ${q.status === 'completed' ? EFT.olive : EFT.gold}`,
                })}
              >
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                    marginBottom: '8px',
                  }}
                >
                  <div>
                    <span
                      style={{
                        fontSize: '14px',
                        fontWeight: 700,
                        marginRight: '8px',
                      }}
                    >
                      {q.title}
                    </span>
                    <span style={eftBadgeStyle(EFT.gold, EFT.goldBg)}>
                      {q.progress_count} / {q.target_count}
                    </span>
                  </div>
                  <div>
                    {q.status === 'available' && (
                      <Button
                        content="Принять задание"
                        color="good"
                        onClick={() => act('accept_quest', { quest_id: q.id })}
                      />
                    )}
                    {q.status === 'accepted' && (
                      <Button
                        content="Сдать задание"
                        color="good"
                        disabled={!q.can_turn_in}
                        onClick={() =>
                          act('complete_quest', { quest_id: q.id })
                        }
                      />
                    )}
                    {q.status === 'completed' && (
                      <span style={eftBadgeStyle(EFT.olive, EFT.oliveBg)}>
                        ВЫПОЛНЕНО
                      </span>
                    )}
                  </div>
                </div>
                <div
                  style={{
                    fontSize: '12px',
                    color: EFT.text,
                    marginBottom: '8px',
                    lineHeight: '1.45',
                  }}
                >
                  {q.status === 'available' ? q.full_dialogue : q.brief}
                </div>
                <div style={{ fontSize: '11px', color: EFT.textMuted }}>
                  Награда:{' '}
                  <b style={{ color: EFT.gold }}>
                    {q.reward_rubles.toLocaleString('ru-RU')} ₽
                  </b>
                  , собранный АКСУ и постоянный доступ к покупке у Завхоза.
                </div>
              </div>
            ))}
          </div>
        )}

        {tab === 'dailies' && (
          <div style={eftPanelStyle()}>
            <div
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                marginBottom: '8px',
                borderBottom: `1px solid ${EFT.border}`,
                paddingBottom: '5px',
              }}
            >
              <span
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  color: EFT.gold,
                  textTransform: 'uppercase',
                }}
              >
                Личные ежедневные поручения (24 ч от принятия)
              </span>
              <Button
                content="Взять ежедневку"
                color="good"
                onClick={() => act('accept_daily')}
              />
            </div>
            {daily_quests.length === 0 ? (
              <Box fontSize="12px" color={EFT.textDim}>
                Активных ежедневок нет.
              </Box>
            ) : (
              daily_quests.map((dq) => (
                <div
                  key={dq.id}
                  style={eftCardStyle(false, EFT.gold, {
                    marginBottom: '6px',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                  })}
                >
                  <div>
                    <div style={{ fontWeight: 700, fontSize: '13px' }}>
                      {dq.title}
                    </div>
                    <div style={{ fontSize: '11px', color: EFT.textMuted }}>
                      Статус: {dq.status} · до {dq.expires_at} · награда:{' '}
                      <b style={{ color: EFT.gold }}>
                        {dq.reward_rubles.toLocaleString('ru-RU')} ₽
                      </b>
                    </div>
                  </div>
                  {dq.status === 'accepted' && (
                    <Button
                      content="Сдать"
                      color="good"
                      onClick={() => act('complete_daily', { daily_id: dq.id })}
                    />
                  )}
                </div>
              ))
            )}
          </div>
        )}

        {tab === 'shop' && (
          <div style={eftPanelStyle()}>
            <div
              style={{
                fontSize: '11px',
                fontWeight: 700,
                color: EFT.gold,
                textTransform: 'uppercase',
                marginBottom: '8px',
                borderBottom: `1px solid ${EFT.border}`,
                paddingBottom: '5px',
              }}
            >
              Ассортимент Завхоза (покупки без права барахолки)
            </div>
            {offers.map((o) => (
              <div
                key={o.id}
                style={eftCardStyle(
                  false,
                  o.unlocked ? EFT.olive : EFT.border,
                  {
                    marginBottom: '6px',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                  },
                )}
              >
                <div>
                  <div style={{ fontWeight: 700, fontSize: '13px' }}>
                    {o.name}
                  </div>
                  {!o.unlocked && (
                    <div style={{ fontSize: '11px', color: EFT.danger }}>
                      Откроется после сдачи «Забытого журнала»
                    </div>
                  )}
                </div>
                <div style={{ display: 'flex', alignItems: 'center' }}>
                  <span
                    style={{
                      color: EFT.gold,
                      fontWeight: 700,
                      marginRight: '10px',
                    }}
                  >
                    {o.price.toLocaleString('ru-RU')} ₽
                  </span>
                  <Button
                    content="Купить"
                    disabled={!o.unlocked || rubles < o.price}
                    onClick={() => act('buy_offer', { offer_id: o.id })}
                  />
                </div>
              </div>
            ))}
          </div>
        )}

        {tab === 'insurance' && (
          <div>
            <div style={eftPanelStyle({ marginBottom: '10px' })}>
              <div
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  color: EFT.gold,
                  textTransform: 'uppercase',
                  marginBottom: '8px',
                  borderBottom: `1px solid ${EFT.border}`,
                  paddingBottom: '5px',
                }}
              >
                Активные полисы и возвраты (хранение 3 дня после уведомления)
              </div>
              {insurance_policies.length === 0 ? (
                <Box fontSize="12px" color={EFT.textDim}>
                  Нет активных полисов или страховых возвратов.
                </Box>
              ) : (
                insurance_policies.map((p) => (
                  <div
                    key={p.id}
                    style={eftCardStyle(false, EFT.info, {
                      marginBottom: '6px',
                      display: 'flex',
                      justifyContent: 'space-between',
                      alignItems: 'center',
                    })}
                  >
                    <div>
                      <b>{p.name}</b> (#{p.item_id}) ·{' '}
                      <span style={{ color: EFT.textMuted }}>{p.status}</span>
                      {p.claim_expires_at && (
                        <span
                          style={{
                            color: EFT.textDim,
                            fontSize: '11px',
                            marginLeft: '6px',
                          }}
                        >
                          (до {p.claim_expires_at})
                        </span>
                      )}
                    </div>
                    {p.status === 'ready_to_claim' && (
                      <Button
                        content="Забрать в схрон"
                        color="good"
                        onClick={() =>
                          act('claim_insurance', { policy_id: p.id })
                        }
                      />
                    )}
                  </div>
                ))
              )}
            </div>

            <div style={eftPanelStyle()}>
              <div
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  color: EFT.textMuted,
                  textTransform: 'uppercase',
                  marginBottom: '8px',
                }}
              >
                Застраховать предмет из схрона (3 000 ₽)
              </div>
              {stash_items.slice(0, 8).map((it) => (
                <div
                  key={it.id}
                  style={eftCardStyle(false, EFT.borderBright, {
                    marginBottom: '5px',
                    display: 'flex',
                    justifyContent: 'space-between',
                    alignItems: 'center',
                  })}
                >
                  <span>
                    {it.name} (#{it.id})
                  </span>
                  <Button
                    content="Застраховать"
                    onClick={() => act('insure_item', { item_id: it.id })}
                  />
                </div>
              ))}
            </div>
          </div>
        )}

        {tab === 'flea' && (
          <div>
            {!flea_unlocked ? (
              <div style={eftPanelStyle()}>
                <div
                  style={{
                    fontSize: '13px',
                    fontWeight: 700,
                    color: EFT.gold,
                    marginBottom: '6px',
                  }}
                >
                  Барахолка закрыта
                </div>
                <div
                  style={{
                    fontSize: '12px',
                    color: EFT.textMuted,
                    marginBottom: '10px',
                  }}
                >
                  Для доступа к барахолке отремонтируйте радиостанцию связи в
                  убежище.
                </div>
                <Button
                  content="Завершить ремонт радиостанции и открыть барахолку"
                  color="good"
                  onClick={() => act('unlock_flea')}
                />
              </div>
            ) : (
              <div>
                <div style={eftPanelStyle({ marginBottom: '10px' })}>
                  <div
                    style={{
                      fontSize: '11px',
                      fontWeight: 700,
                      color: EFT.gold,
                      textTransform: 'uppercase',
                      marginBottom: '8px',
                    }}
                  >
                    Выставить предмет (до 3 лотов · 12 / 24 / 48 ч)
                  </div>
                  <div
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      marginBottom: '8px',
                    }}
                  >
                    <div style={{ marginRight: '8px' }}>
                      <Input
                        value={fleaPrice}
                        placeholder="Цена ₽"
                        width="120px"
                        onInput={(_, val) => setFleaPrice(val)}
                      />
                    </div>
                    {[12, 24, 48].map((h) => (
                      <Button
                        key={h}
                        content={`${h} ч`}
                        selected={fleaHours === h}
                        mr={0.5}
                        onClick={() => setFleaHours(h)}
                      />
                    ))}
                  </div>
                  {stash_items.filter((it) => !!it.flea_eligible).length ===
                  0 ? (
                    <Box fontSize="11px" color={EFT.textDim}>
                      В схроне нет предметов с правом продажи (★).
                    </Box>
                  ) : (
                    stash_items
                      .filter((it) => !!it.flea_eligible)
                      .slice(0, 6)
                      .map((it) => (
                        <div
                          key={it.id}
                          style={eftCardStyle(false, EFT.gold, {
                            marginBottom: '5px',
                            display: 'flex',
                            justifyContent: 'space-between',
                            alignItems: 'center',
                          })}
                        >
                          <span>
                            {it.name} (#{it.id}) ·{' '}
                            <b style={{ color: EFT.gold }}>★ Барахолка</b>
                          </span>
                          <Button
                            content="Выставить"
                            color="good"
                            onClick={() =>
                              act('create_flea_listing', {
                                item_id: it.id,
                                price: Number(fleaPrice) || 10000,
                                duration_hours: fleaHours,
                              })
                            }
                          />
                        </div>
                      ))
                  )}
                </div>

                <div style={eftPanelStyle()}>
                  <div
                    style={{
                      fontSize: '11px',
                      fontWeight: 700,
                      color: EFT.textMuted,
                      textTransform: 'uppercase',
                      marginBottom: '8px',
                    }}
                  >
                    Активные лоты (живут офлайн)
                  </div>
                  {flea_listings.length === 0 ? (
                    <Box fontSize="12px" color={EFT.textDim}>
                      Активных объявлений сейчас нет.
                    </Box>
                  ) : (
                    flea_listings.map((l) => (
                      <div
                        key={l.id}
                        style={eftCardStyle(false, EFT.olive, {
                          marginBottom: '6px',
                          display: 'flex',
                          justifyContent: 'space-between',
                          alignItems: 'center',
                        })}
                      >
                        <div>
                          <b>{l.name}</b> ×{l.quantity} · {l.seller_name} · до{' '}
                          {l.expires_at}
                        </div>
                        <div style={{ display: 'flex', alignItems: 'center' }}>
                          <span
                            style={{
                              color: EFT.gold,
                              fontWeight: 700,
                              marginRight: '10px',
                            }}
                          >
                            {l.price.toLocaleString('ru-RU')} ₽
                          </span>
                          {l.seller_mercenary_id === mercenary_id ? (
                            <Button
                              content="Снять"
                              color="bad"
                              onClick={() =>
                                act('cancel_flea_listing', { listing_id: l.id })
                              }
                            />
                          ) : (
                            <Button
                              content="Купить"
                              color="good"
                              onClick={() =>
                                act('buy_flea_listing', { listing_id: l.id })
                              }
                            />
                          )}
                        </div>
                      </div>
                    ))
                  )}
                </div>
              </div>
            )}
          </div>
        )}

        {tab === 'skills' && (
          <div style={eftPanelStyle()}>
            <div
              style={{
                fontSize: '11px',
                fontWeight: 700,
                color: EFT.gold,
                textTransform: 'uppercase',
                marginBottom: '8px',
                borderBottom: `1px solid ${EFT.border}`,
                paddingBottom: '5px',
              }}
            >
              Полевые (−10% уровня при смерти) и домашние навыки
            </div>
            {skills.map((s) => (
              <div key={s.skill_id} style={{ marginBottom: '8px' }}>
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    fontSize: '12px',
                    marginBottom: '3px',
                  }}
                >
                  <span>{SKILL_NAMES[s.skill_id] || s.skill_id}</span>
                  <b>
                    Ур. {s.level} · {s.xp}/{s.level_cost}
                  </b>
                </div>
                <ProgressBar
                  value={s.xp}
                  maxValue={s.level_cost || 100}
                  color={s.is_field_skill ? 'good' : 'average'}
                />
              </div>
            ))}
          </div>
        )}

        {tab === 'messages' && (
          <div>
            <div style={eftPanelStyle({ marginBottom: '10px' })}>
              <div
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  color: EFT.gold,
                  textTransform: 'uppercase',
                  marginBottom: '8px',
                }}
              >
                Личное сообщение (хранится 7 дней, доходит офлайн)
              </div>
              <div style={{ display: 'flex', alignItems: 'center' }}>
                <div style={{ marginRight: '8px' }}>
                  <Input
                    value={recipientCkey}
                    placeholder="ckey получателя"
                    width="150px"
                    onInput={(_, value) => setRecipientCkey(value)}
                  />
                </div>
                <div style={{ flex: 1, marginRight: '8px' }}>
                  <Input
                    value={msgBody}
                    placeholder="Текст сообщения"
                    fluid
                    onInput={(_, value) => setMsgBody(value)}
                  />
                </div>
                <Button
                  content="Отправить"
                  color="good"
                  onClick={() => {
                    if (recipientCkey.trim() && msgBody.trim()) {
                      act('send_dm', {
                        recipient_ckey: recipientCkey,
                        body: msgBody,
                      });
                      setMsgBody('');
                    }
                  }}
                />
              </div>
            </div>

            <div style={eftPanelStyle()}>
              <div
                style={{
                  fontSize: '11px',
                  fontWeight: 700,
                  color: EFT.textMuted,
                  textTransform: 'uppercase',
                  marginBottom: '8px',
                }}
              >
                Переписка (7 дней)
              </div>
              {direct_messages.length === 0 ? (
                <Box fontSize="12px" color={EFT.textDim}>
                  Сообщений пока нет.
                </Box>
              ) : (
                direct_messages.map((m) => (
                  <div
                    key={m.id}
                    style={eftCardStyle(
                      false,
                      m.sender_ckey === self_ckey ? EFT.info : EFT.gold,
                      { marginBottom: '6px' },
                    )}
                  >
                    <div
                      style={{
                        display: 'flex',
                        justifyContent: 'space-between',
                        fontSize: '11px',
                        color: EFT.textMuted,
                        marginBottom: '3px',
                      }}
                    >
                      <span>
                        <b>{m.sender_name}</b> → {m.recipient_ckey}
                      </span>
                      <span>{m.created_at}</span>
                    </div>
                    <div style={{ fontSize: '12px', color: EFT.text }}>
                      {m.body}
                    </div>
                  </div>
                ))
              )}
            </div>
          </div>
        )}
      </Window.Content>
    </Window>
  );
};
