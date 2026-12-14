/*
 * Copyright 2026 The HarmonyGram Authors
 * Licensed under the Apache License, Version 2.0.
 */

/** Design tokens. Every colour, radius and spacing value in the app comes from here. */
export class Theme {
  static readonly brand: string = '#2F7DF6';
  static readonly brandPressed: string = '#1F63D0';
  static readonly brandSoft: string = '#E8F1FE';

  static readonly background: string = '#FFFFFF';
  static readonly surface: string = '#F5F6F8';
  static readonly surfacePressed: string = '#ECEEF2';

  static readonly textPrimary: string = '#0F1720';
  static readonly textSecondary: string = '#5A6672';
  static readonly textOnBrand: string = '#FFFFFF';
  static readonly danger: string = '#E5484D';
  static readonly success: string = '#2BA471';
  static readonly divider: string = '#E5E8EC';

  static readonly bubbleIncoming: string = '#F1F3F6';
  static readonly bubbleOutgoing: string = '#2F7DF6';

  static readonly spaceXs: number = 4;
  static readonly spaceSm: number = 8;
  static readonly spaceMd: number = 12;
  static readonly spaceLg: number = 16;
  static readonly spaceXl: number = 24;

  static readonly radiusSm: number = 6;
  static readonly radiusMd: number = 12;
  static readonly radiusLg: number = 18;

  static readonly fontCaption: number = 11;
  static readonly fontBody: number = 15;
  static readonly fontTitle: number = 17;
  static readonly fontHeadline: number = 22;

  static readonly avatarSizes: number[] = [44, 40, 36];
}

/** Deterministic avatar tint so a contact keeps the same colour on every device. */
export function avatarColorFor(id: number): string {
  const palette: string[] = [
    '#2F7DF6',
    '#7B61FF',
    '#00A3A3',
    '#E5851C',
    '#D64550',
    '#2BA471',
    '#5A6672'
  ];
  const index: number = Math.abs(id) % palette.length;
  return palette[index];
}