import { BooleanLike } from 'common/react';
import React, { useState } from 'react';

import { useBackend } from '../backend';
import {
  Box,
  Button,
  Flex,
  Input,
  NoticeBox,
  ProgressBar,
  Section,
  Stack,
  Tabs,
} from '../components';
import { Window } from '../layouts';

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
    'quests' | 'shop' | 'skills' | 'messages' | 'insurance' | 'flea' | 'dailies'
  >('quests');
  const [recipientCkey, setRecipientCkey] = useState<string>('');
  const [msgBody, setMsgBody] = useState<string>('');
  const [fleaPrice, setFleaPrice] = useState<string>('12000');
  const [fleaHours, setFleaHours] = useState<number>(24);

  return (
    <Window
      title="EFA · Ноутбук связи, страховка и барахолка"
      width={720}
      height={600}
    >
      <Window.Content scrollable>
        <Stack vertical fill>
          <Stack.Item>
            <Flex justify="space-between" align="center" mb={1} wrap>
              <Tabs>
                <Tabs.Tab
                  selected={tab === 'quests'}
                  onClick={() => setTab('quests')}
                >
                  Задания
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'dailies'}
                  onClick={() => setTab('dailies')}
                >
                  Ежедневки
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'shop'}
                  onClick={() => setTab('shop')}
                >
                  Завхоз
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'insurance'}
                  onClick={() => setTab('insurance')}
                >
                  Страховка
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'flea'}
                  onClick={() => setTab('flea')}
                >
                  Барахолка
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'skills'}
                  onClick={() => setTab('skills')}
                >
                  Навыки
                </Tabs.Tab>
                <Tabs.Tab
                  selected={tab === 'messages'}
                  onClick={() => setTab('messages')}
                >
                  Чат ({direct_messages.length})
                </Tabs.Tab>
              </Tabs>
              <Box bold color="#f6e05e" fontSize="14px">
                {rubles.toLocaleString('ru-RU')} ₽
              </Box>
            </Flex>
          </Stack.Item>

          {(last_error || last_message) && (
            <Stack.Item>
              {last_error ? (
                <NoticeBox danger>{last_error}</NoticeBox>
              ) : (
                <NoticeBox success>{last_message}</NoticeBox>
              )}
            </Stack.Item>
          )}

          {tab === 'quests' && (
            <Stack.Item grow>
              <Stack vertical>
                {quests.map((q) => (
                  <Stack.Item key={q.id}>
                    <Section
                      title={`${q.title} · ${q.progress_count} из ${q.target_count}`}
                      buttons={
                        <>
                          {q.status === 'available' && (
                            <Button
                              content="Принять задание"
                              color="good"
                              onClick={() =>
                                act('accept_quest', { quest_id: q.id })
                              }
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
                            <Box color="#9ae6b4" bold>
                              Выполнено
                            </Box>
                          )}
                        </>
                      }
                    >
                      <Box mb={1} color="#e2e8f0">
                        {q.status === 'available' ? q.full_dialogue : q.brief}
                      </Box>
                      <Box fontSize="12px" color="#a0aec0">
                        Награда:{' '}
                        <b>{q.reward_rubles.toLocaleString('ru-RU')} ₽</b>,
                        собранный АКСУ и постоянный доступ к покупке у Завхоза.
                      </Box>
                    </Section>
                  </Stack.Item>
                ))}
              </Stack>
            </Stack.Item>
          )}

          {tab === 'dailies' && (
            <Stack.Item grow>
              <Section
                title="Личные ежедневные поручения (24 часа от принятия)"
                buttons={
                  <Button
                    content="Взять ежедневку"
                    color="good"
                    onClick={() => act('accept_daily')}
                  />
                }
              >
                {daily_quests.length === 0 ? (
                  <Box color="#a0aec0" fontSize="12px">
                    Активных ежедневок нет. Срок 24 часа фиксируется сервером в
                    момент принятия.
                  </Box>
                ) : (
                  <Stack vertical>
                    {daily_quests.map((dq) => (
                      <Stack.Item key={dq.id}>
                        <Flex
                          justify="space-between"
                          align="center"
                          p={0.75}
                          style={{
                            backgroundColor: '#1a2028',
                            border: '1px solid #2d3748',
                            borderRadius: '4px',
                          }}
                        >
                          <Box>
                            <b>{dq.title}</b>
                            <Box fontSize="11px" color="#a0aec0">
                              Статус: {dq.status} · до {dq.expires_at} ·
                              награда:{' '}
                              {dq.reward_rubles.toLocaleString('ru-RU')} ₽
                            </Box>
                          </Box>
                          {dq.status === 'accepted' && (
                            <Button
                              content="Сдать"
                              color="good"
                              onClick={() =>
                                act('complete_daily', { daily_id: dq.id })
                              }
                            />
                          )}
                        </Flex>
                      </Stack.Item>
                    ))}
                  </Stack>
                )}
              </Section>
            </Stack.Item>
          )}

          {tab === 'shop' && (
            <Stack.Item grow>
              <Section title="Ассортимент Завхоза (покупки без права барахолки)">
                <Stack vertical>
                  {offers.map((o) => (
                    <Stack.Item key={o.id}>
                      <Flex
                        justify="space-between"
                        align="center"
                        p={0.75}
                        style={{
                          backgroundColor: '#1a2028',
                          border: '1px solid #2d3748',
                          borderRadius: '4px',
                        }}
                      >
                        <Box>
                          <b>{o.name}</b>
                          {!o.unlocked && (
                            <Box fontSize="11px" color="#feb2b2">
                              Откроется после сдачи задания «Забытый журнал»
                            </Box>
                          )}
                        </Box>
                        <Flex gap={1} align="center">
                          <Box color="#f6e05e">
                            {o.price.toLocaleString('ru-RU')} ₽
                          </Box>
                          <Button
                            content="Купить"
                            disabled={!o.unlocked || rubles < o.price}
                            onClick={() => act('buy_offer', { offer_id: o.id })}
                          />
                        </Flex>
                      </Flex>
                    </Stack.Item>
                  ))}
                </Stack>
              </Section>
            </Stack.Item>
          )}

          {tab === 'insurance' && (
            <Stack.Item grow>
              <Stack vertical>
                <Stack.Item>
                  <Section title="Готовые и активные полисы (хранение возврата — 3 дня)">
                    {insurance_policies.length === 0 ? (
                      <Box color="#a0aec0" fontSize="12px">
                        Нет активных полисов или страховых возвратов.
                      </Box>
                    ) : (
                      <Stack vertical>
                        {insurance_policies.map((p) => (
                          <Stack.Item key={p.id}>
                            <Flex justify="space-between" align="center">
                              <Box>
                                <b>{p.name}</b> (#{p.item_id}) —{' '}
                                <span>{p.status}</span>
                                {p.claim_expires_at && (
                                  <span
                                    style={{
                                      color: '#a0aec0',
                                      fontSize: '11px',
                                    }}
                                  >
                                    {' '}
                                    (забрать до {p.claim_expires_at})
                                  </span>
                                )}
                              </Box>
                              {p.status === 'ready_to_claim' && (
                                <Button
                                  content="Забрать в схрон"
                                  color="good"
                                  onClick={() =>
                                    act('claim_insurance', { policy_id: p.id })
                                  }
                                />
                              )}
                            </Flex>
                          </Stack.Item>
                        ))}
                      </Stack>
                    )}
                  </Section>
                </Stack.Item>
                <Stack.Item>
                  <Section title="Застраховать предмет из схрона (3 000 ₽)">
                    <Stack vertical>
                      {stash_items.slice(0, 8).map((it) => (
                        <Stack.Item key={it.id}>
                          <Flex justify="space-between" align="center">
                            <Box>
                              {it.name} (#{it.id})
                            </Box>
                            <Button
                              content="Застраховать"
                              onClick={() =>
                                act('insure_item', { item_id: it.id })
                              }
                            />
                          </Flex>
                        </Stack.Item>
                      ))}
                    </Stack>
                  </Section>
                </Stack.Item>
              </Stack>
            </Stack.Item>
          )}

          {tab === 'flea' && (
            <Stack.Item grow>
              {!flea_unlocked ? (
                <Section title="Барахолка закрыта">
                  <Box mb={1} color="#cbd5e0">
                    Для доступа к барахолке отремонтируйте радиостанцию связи в
                    убежище.
                  </Box>
                  <Button
                    content="Завершить ремонт радиостанции и открыть барахолку"
                    color="good"
                    onClick={() => act('unlock_flea')}
                  />
                </Section>
              ) : (
                <Stack vertical>
                  <Stack.Item>
                    <Section title="Выставить предмет (лимит 3 лота · 12 / 24 / 48 ч)">
                      <Flex gap={1} mb={1} align="center">
                        <Input
                          value={fleaPrice}
                          placeholder="Цена ₽"
                          width="110px"
                          onInput={(_, val) => setFleaPrice(val)}
                        />
                        {[12, 24, 48].map((h) => (
                          <Button
                            key={h}
                            content={`${h} ч`}
                            selected={fleaHours === h}
                            onClick={() => setFleaHours(h)}
                          />
                        ))}
                      </Flex>
                      <Stack vertical>
                        {stash_items
                          .filter((it) => !!it.flea_eligible)
                          .slice(0, 6)
                          .map((it) => (
                            <Stack.Item key={it.id}>
                              <Flex justify="space-between" align="center">
                                <Box>
                                  {it.name} (#{it.id}) · <b>Барахолка</b>
                                </Box>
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
                              </Flex>
                            </Stack.Item>
                          ))}
                      </Stack>
                    </Section>
                  </Stack.Item>
                  <Stack.Item>
                    <Section title="Активные лоты барахолки (живут офлайн)">
                      {flea_listings.length === 0 ? (
                        <Box color="#a0aec0" fontSize="12px">
                          Активных объявлений сейчас нет.
                        </Box>
                      ) : (
                        <Stack vertical>
                          {flea_listings.map((l) => (
                            <Stack.Item key={l.id}>
                              <Flex justify="space-between" align="center">
                                <Box>
                                  <b>{l.name}</b> ×{l.quantity} · продавец:{' '}
                                  {l.seller_name} · до {l.expires_at}
                                </Box>
                                <Flex gap={1} align="center">
                                  <Box color="#f6e05e">
                                    {l.price.toLocaleString('ru-RU')} ₽
                                  </Box>
                                  {l.seller_mercenary_id === mercenary_id ? (
                                    <Button
                                      content="Снять"
                                      color="bad"
                                      onClick={() =>
                                        act('cancel_flea_listing', {
                                          listing_id: l.id,
                                        })
                                      }
                                    />
                                  ) : (
                                    <Button
                                      content="Купить"
                                      color="good"
                                      onClick={() =>
                                        act('buy_flea_listing', {
                                          listing_id: l.id,
                                        })
                                      }
                                    />
                                  )}
                                </Flex>
                              </Flex>
                            </Stack.Item>
                          ))}
                        </Stack>
                      )}
                    </Section>
                  </Stack.Item>
                </Stack>
              )}
            </Stack.Item>
          )}

          {tab === 'skills' && (
            <Stack.Item grow>
              <Section title="Полевые (штраф −10% уровня при смерти) и домашние навыки">
                <Stack vertical>
                  {skills.map((s) => (
                    <Stack.Item key={s.skill_id}>
                      <Box mb={0.5}>
                        <Flex justify="space-between" fontSize="12px" mb={0.25}>
                          <span>{SKILL_NAMES[s.skill_id] || s.skill_id}</span>
                          <b>
                            Ур. {s.level} · {s.xp}/{s.level_cost}
                          </b>
                        </Flex>
                        <ProgressBar
                          value={s.xp}
                          maxValue={s.level_cost || 100}
                          color={s.is_field_skill ? 'good' : 'average'}
                        />
                      </Box>
                    </Stack.Item>
                  ))}
                </Stack>
              </Section>
            </Stack.Item>
          )}

          {tab === 'messages' && (
            <Stack.Item grow>
              <Stack vertical>
                <Stack.Item>
                  <Section title="Отправить личное сообщение (хранится 7 дней, доходит офлайн)">
                    <Flex gap={1} mb={0.75} align="center">
                      <Input
                        value={recipientCkey}
                        placeholder="ckey получателя"
                        width="160px"
                        onInput={(_, value) => setRecipientCkey(value)}
                      />
                      <Input
                        value={msgBody}
                        placeholder="Текст сообщения"
                        fluid
                        onInput={(_, value) => setMsgBody(value)}
                      />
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
                    </Flex>
                  </Section>
                </Stack.Item>
                <Stack.Item grow>
                  <Section title="Переписка (последние 7 дней)">
                    {direct_messages.length === 0 ? (
                      <Box color="#a0aec0" fontSize="12px">
                        Сообщений пока нет.
                      </Box>
                    ) : (
                      <Stack vertical>
                        {direct_messages.map((m) => (
                          <Stack.Item key={m.id}>
                            <Box
                              p={0.75}
                              style={{
                                backgroundColor:
                                  m.sender_ckey === self_ckey
                                    ? '#1a2a38'
                                    : '#1e242d',
                                border: '1px solid #2d3748',
                                borderRadius: '4px',
                              }}
                            >
                              <Flex
                                justify="space-between"
                                fontSize="11px"
                                color="#a0aec0"
                                mb={0.25}
                              >
                                <span>
                                  <b>{m.sender_name}</b> → {m.recipient_ckey}
                                </span>
                                <span>{m.created_at}</span>
                              </Flex>
                              <Box color="#edf2f7">{m.body}</Box>
                            </Box>
                          </Stack.Item>
                        ))}
                      </Stack>
                    )}
                  </Section>
                </Stack.Item>
              </Stack>
            </Stack.Item>
          )}
        </Stack>
      </Window.Content>
    </Window>
  );
};
