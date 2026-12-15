/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

import { ContactHit } from '@harmonygram/core';
import { Avatar, Theme } from '@harmonygram/ui';
import { ContactSection } from './ContactsViewModel';

/**
 * Directory screen.
 *
 * Stateless: the page holds a `ContactsViewModel` and feeds this component the
 * already-ranked rows. When a query is active the section headers disappear,
 * because alphabetical grouping over a relevance-ordered list would be wrong.
 */
@Component
export struct ContactsPage {
  @Prop hits: ContactHit[] = [];
  @Prop sections: ContactSection[] = [];
  @Prop query: string = '';
  @Prop selectionMode: boolean = false;
  @Prop selectedIds: number[] = [];
  @Prop online: number[] = [];

  onQuery: (query: string) => void = () => {};
  onOpenContact: (userId: number) => void = () => {};
  onToggleSelect: (userId: number) => void = () => {};
  onNewChat: () => void = () => {};

  private isSelected(userId: number): boolean {
    return this.selectedIds.indexOf(userId) >= 0;
  }

  private isOnline(userId: number): boolean {
    return this.online.indexOf(userId) >= 0;
  }

  build() {
    Column() {
      Row({ space: Theme.spaceSm }) {
        TextInput({ text: this.query, placeholder: '搜索联系人或 @用户名' })
          .layoutWeight(1)
          .height(38)
          .fontSize(Theme.fontBody)
          .backgroundColor(Theme.surface)
          .borderRadius(Theme.radiusLg)
          .onChange((value: string) => {
            this.onQuery(value);
          })
        Button('新建')
          .height(38)
          .fontSize(Theme.fontBody)
          .backgroundColor(Theme.brandSoft)
          .fontColor(Theme.brand)
          .onClick(() => {
            this.onNewChat();
          })
      }
      .width('100%')
      .padding({ left: Theme.spaceMd, right: Theme.spaceMd, top: Theme.spaceSm, bottom: Theme.spaceSm })

      if (this.hits.length === 0) {
        Column({ space: Theme.spaceSm }) {
          Text('没有匹配的联系人')
            .fontSize(Theme.fontBody)
            .fontColor(Theme.textSecondary)
          Text('换个关键词，或按号码搜索')
            .fontSize(Theme.fontCaption)
            .fontColor(Theme.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.sections.length > 0) {
        List() {
          ForEach(
            this.sections,
            (section: ContactSection) => {
              ListItemGroup({ header: this.sectionHeader(section.letter) }) {
                ForEach(
                  section.hits.slice(),
                  (hit: ContactHit) => {
                    ListItem() {
                      this.row(hit)
                    }
                  },
                  (hit: ContactHit) => `s-${hit.contact.userId}`
                )
              }
            },
            (section: ContactSection) => `sec-${section.letter}`
          )
        }
        .layoutWeight(1)
        .divider({ strokeWidth: 1, color: Theme.divider, startMargin: 56, endMargin: 0 })
      } else {
        List() {
          ForEach(
            this.hits,
            (hit: ContactHit) => {
              ListItem() {
                this.row(hit)
              }
            },
            (hit: ContactHit) => `h-${hit.contact.userId}`
          )
        }
        .layoutWeight(1)
        .divider({ strokeWidth: 1, color: Theme.divider, startMargin: 56, endMargin: 0 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.background)
  }

  @Builder
  sectionHeader(letter: string) {
    Text(letter)
      .fontSize(Theme.fontCaption)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.textSecondary)
      .width('100%')
      .padding({ left: Theme.spaceMd, top: Theme.spaceXs, bottom: Theme.spaceXs })
      .backgroundColor(Theme.surface)
  }

  @Builder
  row(hit: ContactHit) {
    Row({ space: Theme.spaceMd }) {
      if (this.selectionMode) {
        Text(this.isSelected(hit.contact.userId) ? '●' : '○')
          .fontSize(18)
          .fontColor(this.isSelected(hit.contact.userId) ? Theme.brand : Theme.textSecondary)
      }
      Avatar({
        title: hit.contact.displayName,
        seed: hit.contact.userId,
        diameter: 40,
        online: this.isOnline(hit.contact.userId)
      })
      Column({ space: 2 }) {
        Text(hit.contact.displayName)
          .fontSize(Theme.fontBody)
          .fontColor(Theme.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(hit.contact.username.length > 0 ? `@${hit.contact.username}` : '未设置用户名')
          .fontSize(Theme.fontCaption)
          .fontColor(Theme.textSecondary)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (hit.reason === 'phone') {
        Text('号码匹配')
          .fontSize(Theme.fontCaption)
          .fontColor(Theme.textSecondary)
      }
    }
    .width('100%')
    .height(60)
    .padding({ left: Theme.spaceMd, right: Theme.spaceMd })
    .onClick(() => {
      if (this.selectionMode) {
        this.onToggleSelect(hit.contact.userId);
      } else {
        this.onOpenContact(hit.contact.userId);
      }
    })
  }
}