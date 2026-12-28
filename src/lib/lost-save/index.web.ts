/** The computer app writes its saves in another way. */
export type LostSave = { savedAt: number; sha: string };

export const findLostSave = async (_gamePath: string): Promise<LostSave | null> => null;
export async function takeLostSave(_gamePath: string, _lost: LostSave): Promise<void> {}
